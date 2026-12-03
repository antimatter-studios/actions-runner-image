const { execFileSync } = require('node:child_process');
const { rmSync } = require('node:fs');
const { basename, dirname, resolve } = require('node:path');

function isMountPoint(target) {
  try {
    execFileSync('mountpoint', ['-q', target]);
    return true;
  } catch (error) {
    if (error.status === 32) return false;
    throw error;
  }
}

function unmountTools() {
  const { STATE_tool_mounts, RUNNER_TEMP } = process.env;
  if (!STATE_tool_mounts) return;

  const { folder, targets } = JSON.parse(STATE_tool_mounts);
  if (dirname(folder) !== resolve(RUNNER_TEMP) || !/^tool-mount\.[a-zA-Z0-9]{6}$/.test(basename(folder))) {
    throw new Error('invalid cleanup directory');
  }
  if (!Array.isArray(targets) || targets.some(target => !/^\/opt\/tools\/[a-z0-9][a-z0-9.-]*$/.test(target))) {
    throw new Error('invalid mount folder');
  }

  let failed = false;
  for (const target of targets.reverse()) {
    try {
      if (isMountPoint(target)) {
        execFileSync('sudo', ['-n', 'umount', target], { stdio: 'inherit' });
      }
      execFileSync('sudo', ['-n', 'rmdir', target], { stdio: 'inherit' });
    } catch (error) {
      console.error(`Tool layers: ${error.message}`);
      failed = true;
    }
  }
  if (failed) {
    process.exitCode = 1;
  } else {
    rmSync(folder, { recursive: true, force: true });
  }
}

try {
  unmountTools();
} catch (error) {
  console.error(`Tool layers: ${error.message}`);
  process.exitCode = 1;
}
