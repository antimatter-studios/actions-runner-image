# A Rust tool layer: one pinned toolchain, with every component and target our Linux workflows add,
# for runner pods to mount read-only as an image volume (pulumi-pipeline-runners' toolLayers). The
# runner links rustup/toolchains/<toolchain> into the job's ~/.rustup and cargo/bin into ~/.cargo/bin,
# so `rustup toolchain install <version>` (dtolnay/rust-toolchain) and rust-toolchain.toml find it
# installed and download and write nothing.
#
# A component or target missing here cannot be added in a job (rustup cannot write into the layer),
# so the lists below are everything the workflows ask for. Only pinned versions: rustup would try
# to update a channel such as stable in place.
#
# BASE is the official rust image of the version, pinned by digest; its rustup and toolchain are
# the same ones a job would install.
ARG BASE
FROM ${BASE} AS build
ARG COMPONENTS
ARG TARGETS
RUN set -eu; \
    if [ -n "$COMPONENTS" ]; then rustup component add $COMPONENTS; fi; \
    if [ -n "$TARGETS" ]; then rustup target add $TARGETS; fi; \
    rm -rf "$RUSTUP_HOME/downloads" "$RUSTUP_HOME/tmp" "$CARGO_HOME/registry" "$CARGO_HOME/env"; \
    mkdir -p /layer; cp -a "$RUSTUP_HOME" /layer/rustup; cp -a "$CARGO_HOME" /layer/cargo; \
    rustc --version; ls /layer/rustup/toolchains /layer/cargo/bin

FROM scratch
COPY --from=build /layer/ /
