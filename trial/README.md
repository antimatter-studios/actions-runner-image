# Trial: two tool layers mounted into one job (2026-12-04)

Not for merge. Records the mechanism and the numbers behind it.

## Mechanism

- Each tool is a one-layer OCI image built `FROM scratch` (`layers/*.Dockerfile`):
  `rust-1.95` (rustc, cargo, clippy, rustfmt; 845 MB unpacked, 217 MB compressed) and
  `node-22` (node, npm; 190 MB unpacked, 48 MB compressed).
- The pod lists them as Kubernetes **image volumes**, read-only at `/opt/tool-layers/<name>`.
  containerd pulls and unpacks each once per node and keeps it.
- In the job, `tool-layer.sh <name>` (the body of each `uses:` action) mounts OverlayFS at
  `/opt/tools/<name>`: lower = the image volume, upper = an empty directory in `RUNNER_TEMP`.
  It appends `/opt/tools/<name>/bin` to `GITHUB_PATH`. Nothing of the tool is copied.
- Without the volume (GitHub-hosted, VPS, today's Ryzen pool) the same script downloads the
  layer blob, checks its digest and extracts it: the per-job path that is being replaced.

## Result (local pod on the Ryzen node, runner image 2.338.2-f8eda1f, same securityContext)

`hostUsers: false`, `SYS_ADMIN`, RuntimeDefault seccomp, AppArmor unconfined, `/dev/fuse` resource,
`_work` and `/tmp` emptyDirs. Two image volumes added. All six commands resolved from
`/opt/tools/*/bin` in a later step; `rustc -O` built and ran a binary; `node -e` ran.

Bytes written to nvme0n1 (cgroup v2 io.stat wbytes, after `sync`; root fs is btrfs zstd:1,
so these are compressed bytes on disk):

| run | mount: pod | mount: k3s | extract: pod | extract: k3s | setup s (mount / extract) |
|---|---|---|---|---|---|
| 1 | 4.05 MB | 4.05 MB | 192.4 MB | 3.3 MB | 0.02 / 7.1 |
| 2 | 3.26 MB | 7.82 MB | 112.1 MB | 6.9 MB | 0.09 / 8.8 |
| 3 | 1.69 MB | 16.68 MB | 170.5 MB | 4.5 MB | 0.38 / 7.6 |

- k3s.service cgroup counts every pod's kubelet/containerd activity on the node, so its
  per-run figure is background, the same order in both columns.
- Job scratch (`du -sb _work`) was 4,336,326 bytes in every run of both cases (the test
  binary); the overlay uppers stayed empty.
- Extract writes ~1.04 GB logical per job; btrfs compression makes it 112–192 MB physical,
  and btrfs metadata (charged to the root cgroup) is not in that figure. On an uncompressed
  disk, or GitHub-hosted, it is the full 1.04 GB plus the 265 MB download.
- One time per node (first pod with the volumes, cold): k3s cgroup 358 MB physical, pull
  30 s. Logical: 265 MB blobs + 1.035 GB unpacked.
- /proc/diskstats deltas were unusable: 13 runner pods were busy, and a 40 s idle window
  with no trial pod wrote 2.7–3.5 GB.
