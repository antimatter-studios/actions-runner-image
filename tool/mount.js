const { execFileSync } = require('node:child_process');
const { appendFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync } = require('node:fs');
const { join, resolve } = require('node:path');

function sudo(...args) {
  execFileSync('sudo', ['-n', ...args], { stdio: 'inherit' });
}

function mountTools() {
  if (process.platform !== 'linux' || process.arch !== 'x64') {
    throw new Error('requires Linux x86_64');
  }

  const { INPUT_TOOLS, RUNNER_TEMP, RUNNER_ENVIRONMENT, GITHUB_STATE, GITHUB_PATH } = process.env;
  const input = INPUT_TOOLS?.trim();
  if (!input) throw new Error('choose at least one tool');
  const names = input.split(/\s+/);
  const layers = join(RUNNER_TEMP, 'tool-layers');
  const list = join(layers, 'layers.tsv');
  if (!statSync(list, { throwIfNoEntry: false })?.isFile()) throw new Error(`missing layer list: ${list}`);
  const rows = readFileSync(list, 'utf8')
    .split(/\r?\n/).map(line => line.split('\t'));

  const seen = new Set();
  const tools = names.map(name => {
    if (!/^[a-z0-9][a-z0-9.-]*$/.test(name)) throw new Error(`invalid tool name '${name}'`);
    if (seen.has(name)) throw new Error(`duplicate tool '${name}' in tools input`);
    seen.add(name);
    const matches = rows.filter(([entry]) => entry === name);
    if (!matches.length) throw new Error(`unknown tool '${name}' in layers.tsv`);
    if (matches.length > 1) throw new Error(`duplicate entries for '${name}' in layers.tsv`);
    const [, file, digest, target, bin] = matches[0];
    if (matches[0].length !== 5 || !/^[a-z0-9][a-z0-9.-]*\.tar\.zst$/.test(file)
        || !/^[0-9a-f]{64}$/.test(digest) || target !== `/opt/tools/${name}` || bin !== 'bin') {
      throw new Error(`invalid layer row for '${name}'`);
    }
    return { name, archive: join(layers, file), digest, target };
  });

  if (RUNNER_ENVIRONMENT === 'self-hosted') {
    const propagation = execFileSync('findmnt', ['-n', '-o', 'PROPAGATION', '-T', '/opt'], { encoding: 'utf8' });
    if (propagation.includes('shared')) throw new Error('/opt is on a shared mount');
  }

  const state = { folder: mkdtempSync(resolve(RUNNER_TEMP, 'tool-mount.')), targets: [] };
  // The runner passes the latest saved snapshot to the post step.
  const saveState = () => appendFileSync(GITHUB_STATE, `tool_mounts=${JSON.stringify(state)}\n`);
  try {
    saveState();
  } catch (error) {
    rmSync(state.folder);
    throw error;
  }

  for (const { name, archive, digest, target } of tools) {
    if (!statSync(archive, { throwIfNoEntry: false })?.isFile()) {
      throw new Error(`missing layer for '${name}': ${archive}`);
    }
    const hash = execFileSync('sha256sum', ['--', archive], { encoding: 'utf8' }).split(/\s+/, 1)[0];
    if (hash !== digest) throw new Error(`SHA-256 mismatch for '${name}': ${archive}`);

    const work = join(state.folder, name);
    const lower = join(work, 'lower');
    const upper = join(work, 'upper');
    const workdir = join(work, 'work');
    for (const folder of [lower, upper, workdir]) mkdirSync(folder, { recursive: true });
    execFileSync('tar', ['--zstd', '--no-same-owner', '--no-same-permissions', '-xf', archive, '-C', lower], { stdio: 'inherit' });
    if (!statSync(join(lower, 'bin'), { throwIfNoEntry: false })?.isDirectory()) {
      throw new Error(`missing bin folder in layer '${name}'`);
    }

    sudo('mkdir', '-p', '/opt/tools');
    try {
      sudo('mkdir', target);
    } catch (error) {
      throw new Error(`mount folder already exists or could not be created: ${target}`, { cause: error });
    }
    try {
      sudo('mount', '-t', 'overlay', '-o',
        `nosuid,nodev,userxattr,lowerdir=${lower},upperdir=${upper},workdir=${workdir}`, 'overlay', target);
    } catch (error) {
      sudo('rmdir', target);
      throw new Error(`OverlayFS mount failed for '${name}' at ${target}`, { cause: error });
    }

    state.targets.push(target);
    try {
      saveState();
    } catch (error) {
      sudo('umount', target);
      sudo('rmdir', target);
      throw error;
    }
  }

  appendFileSync(GITHUB_PATH, state.targets.map(target => `${target}/bin\n`).join(''));
}

try {
  mountTools();
} catch (error) {
  console.error(`Tool layers: ${error.message}`);
  process.exitCode = 1;
}
