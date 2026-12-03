# actions-runner-image

## Use Rust and Node

```yaml
- name: check out
  uses: actions/checkout@v6
- name: rust 1.95
  uses: antimatter-studios/actions-runner-image@rust-1.95
- name: node 22
  uses: antimatter-studios/actions-runner-image@node-22
- name: test suite
  run: something.sh
```

Each step adds the tool to PATH on Linux x64. Rust includes Clippy and rustfmt.
An action can run twice in the same job. Writes go into a temporary layer.

The runner first looks for `/opt/tool-layers/<sha256>/`. A server can put a verified,
unpacked copy there and mount the store read-only. When the copy is absent, the
step downloads the public archive and checks the SHA-256 from the tool tag.
Runners can set `TOOL_LAYER_LOCAL_DIR` to require a local copy. That folder can
hold an unpacked `<sha256>/` directory or a `<name>-linux-x64-<sha256>.tar.zst`
archive. A missing or invalid copy in an explicit folder fails the step.

## Add a tool version

1. Copy the closest folder under `tools/`. Update `install.sh` to install the version
   into its first argument. Pass the new folder name to `mount-layer.sh` in `action.yml`.
2. Add the version to the PR test when it replaces a version in the example.
3. When the folder reaches `main`, GitHub builds the layer in a read-only job.
   The publish job checks that archive, uploads it and its checksum to a draft,
   then publishes the release with its tag. A rerun can replace a draft. Use a
   new folder name such as `rust-1.95-2` to fix a published version.

The owner can also run **Publish a tool layer** from `main`. Leave **Print the plan
only** on for a preview, or run `scripts/publish-tool rust-1.95 --dry-run` locally.
Pull requests test the same actions with build artifacts.

## Runner image

`ghcr.io/antimatter-studios/actions-runner`: the image the ARC runner scale sets on the
antimatter-vps cluster run. It is `ghcr.io/actions/actions-runner` plus the OS tools GitHub's
`ubuntu-24.04` image preinstalls and our workflows expect (build-essential, clang, cmake, the
autotools, Python with PyYAML and pipx, Ruby with bundler, PowerShell, GitHub CLI, jq, yq, ntfs-3g,
udev, kmod, lsof, QEMU for x86_64 KVM guests, network and compression tools, man pages). Everything is installed at build
time: a runner pod runs `run.sh` and nothing else, so it never waits on an apt mirror. Add a tool a
job needs here, not to a workflow's `sudo apt-get` or to the pod's startup, and add it to the
build's final check so the build fails if it is missing.

What GitHub's image has and this one does not, on purpose: Node.js, Java, .NET, Android, Swift,
Julia, Kotlin, browsers and Xvfb, Homebrew, Miniconda, vcpkg, the cloud CLIs (AWS, Azure, Google
Cloud), kubectl, Helm, Pulumi and Docker Compose. Workflows can add tools with a separate step.

`packages.microsoft.com` (for PowerShell) and `cli.github.com/packages` (for `gh`) are apt sources
only while the image is built. Jobs do not have them, so their outages cannot fail their
`apt-get update`. The `gh` repository's keyring is pinned by SHA-256.

Ruby and Python come from the distribution, as on GitHub's image. Add a versioned Rust or
Node toolchain as a separate layer.

The base image is pinned by tag and digest, and Dependabot bumps it. A pull request builds the
image and runs its checks; every push to `main` publishes `<runner version>-<short sha>` and prints
the reference with its digest in the run summary. antimatter-vps pins that reference, digest
included, in `src/githubActionsRunners.ts`.
