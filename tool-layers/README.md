# Tool layers

Images that runner pods mount read-only at `/opt/tool-layers/<name>` (Kubernetes image volumes,
pulumi-pipeline-runners' `toolLayers`). A job then finds its toolchain already installed, instead of
downloading and unpacking it onto the node's disk for every job.

At pod start the runner links what a layer holds into the job's home:

- `rustup/toolchains/<toolchain>` into `~/.rustup/toolchains`, with its `rustup/update-hashes` file
- `cargo/bin/<name>` into `~/.cargo/bin`, which is put on `PATH`
- `toolcache/<tool>/<version>` into the runner's tool cache, for the `actions/setup-*` actions

They are built as eStargz (`.github/workflows/tool-layers.yaml`), so a node with the stargz
snapshotter fetches only the files jobs open.

| Layer | Image | Holds |
| --- | --- | --- |
| `rust-1.95.0` | `ghcr.io/antimatter-studios/tool-layer-rust:1.95.0-<sha>` | rustfmt, clippy, llvm-tools-preview, rust-src; i686, wasm32 and aarch64-linux std |
| `rust-1.89.0` | `ghcr.io/antimatter-studios/tool-layer-rust:1.89.0-<sha>` | rustfmt, clippy (MSRV jobs) |

A component or target a layer lacks cannot be added in a job: rustup cannot write into the layer.
Add it to the layer's list in the workflow instead. Layers hold pinned versions only, never a
channel such as `stable`, which rustup would try to update in place.
