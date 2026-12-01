---
type: added
---

Minimal, hardened Alpine Linux base image from the official minirootfs

- The lines are Alpine `3.24`, `3.23` and `3.22`
- The `runtime` variant runs as the `nonroot` user `65532` without a shell or package manager, the `builder` variant has BusyBox and apk and runs as root
- The packages are always current, upgraded to their newest version in the Alpine branch between Alpine releases
- The platforms are `amd64`, `arm64`, `arm/v7`, `arm/v6`, `386`, `riscv64`, `ppc64le`, `s390x` and `loong64`
