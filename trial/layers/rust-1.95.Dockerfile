FROM docker.io/library/rust:1.95.0-slim-trixie AS build
RUN rustup component add clippy rustfmt \
 && tc=$(rustup toolchain list | awk 'NR==1{print $1}') \
 && cp -a "$RUSTUP_HOME/toolchains/$tc" /layer \
 && rm -rf /layer/share/doc /layer/share/man
FROM scratch
COPY --from=build /layer/ /
