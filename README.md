# actions-runner-image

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
Cloud), kubectl, Helm, Pulumi and Docker Compose. Workflows that need one install it, mostly
through a `setup-*` action.

`packages.microsoft.com` (for PowerShell) and `cli.github.com/packages` (for `gh`) are apt sources
only while the image is built. Jobs do not have them, so their outages cannot fail their
`apt-get update`. The `gh` repository's keyring is pinned by SHA-256.

Version-pinned language toolchains (Go, Node, Rust, Helm) do not belong here: workflows use
`setup-*` actions. Ruby and Python are the distribution's, as on GitHub's image, for scripts.

The base image is pinned by tag and digest, and Dependabot bumps it. A pull request builds the
image and runs its checks; every push to `main` publishes `<runner version>-<short sha>` and prints
the reference with its digest in the run summary. antimatter-vps pins that reference, digest
included, in `src/githubActionsRunners.ts`.

## Rust and Node layer example

```yaml
- name: check out
  uses: actions/checkout@v6
- name: rust 1.95
  uses: antimatter-studios/actions-runner-image/tools/rust-1.95@ci/two-tool-layers
- name: node 22
  uses: antimatter-studios/actions-runner-image/tools/node-22@ci/two-tool-layers
- name: test suite
  run: bash .github/tests/test-suite.sh
```

Each tool step downloads its layer from the build job in the same run, checks
its SHA-256, and adds the tool to PATH. The layer has a temporary writable
folder, so writes leave the original files intact. Use a fresh Linux x64
runner for each job.

The example uses Ubuntu 24.04 and homelab runners. Fork PRs use Ubuntu 24.04
only. The action references point to this PR branch while the example is under
review. A published action can use a version tag such as `@v1`.
