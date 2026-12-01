# Alpine

[![Release](https://img.shields.io/github/actions/workflow/status/peakimages/alpine/release.yaml?branch=main&label=release)](https://github.com/peakimages/alpine/actions/workflows/release.yaml)
[![Alpine](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2Fpeakimages%2Falpine%2Fmain%2Fsrc%2Fupstream.json&query=%24.alpine.latest.version&label=alpine)](https://github.com/peakimages/alpine/releases)
[![License](https://img.shields.io/github/license/peakimages/alpine)](LICENSE)
[![Docker pulls](https://img.shields.io/docker/pulls/peakimages/alpine)](https://hub.docker.com/r/peakimages/alpine)
[![Image size](https://img.shields.io/docker/image-size/peakimages/alpine/latest?arch=amd64)](https://hub.docker.com/r/peakimages/alpine)

## Introduction

A minimal and hardened Alpine Linux base image from the official minirootfs, in two variants for nine platforms: `runtime` runs programs that need musl, `builder` builds programs on alpine linux.

> [!IMPORTANT]
> `peakimages/alpine` is currently **v0** and subject to breaking changes prior to `v1.0.0`. Pin to a specific version like `peakimages/alpine:3.24.4-v0.1.0` to avoid breaking changes.

### What Makes This Image Different?

The official `alpine` image runs as root with BusyBox and apk, and keeps the packages of its release until the next one. This image builds the program in `builder` and runs it in `runtime`, which holds nothing but musl, the CA certificates and the users.

- ✅ Secure by Default: `runtime` runs as unprivileged user `65532`, no shell, no package manager, read-only root filesystem supported
- ✅ Patched Between Releases: Packages are upgraded as soon as the Alpine branch has a newer version, much more often than Alpine releases, while the official image waits for the next release
- ✅ Verified Source: The minirootfs is checked against the signature of the Alpine release key, every package against the signed index of the Alpine repository
- ✅ Modern Architecture: OCI labels, reproducible builds, provenance and SBOM attestations
- ✅ Always Current: alpinelinux.org is checked every two hours, new Alpine releases and branches become new images automatically
- ✅ Multi-Architecture: Builds for `linux/amd64`, `linux/arm64`, `linux/arm/v7`, `linux/arm/v6`, `linux/386`, `linux/riscv64`, `linux/ppc64le`, `linux/s390x` and `linux/loong64`
- ✅ Tested: Every release is tested in both variants on all nine platforms before it is published

## Comparison

To see a comparison of this image with the official Alpine image and Docker Hardened Images, see [docs/comparison.md](docs/comparison.md).

## Getting Started

Build the program in `builder` and copy it into `runtime` in the next stage. `runtime` runs it as `nonroot` in `/home/nonroot`, and every user can write `/tmp`.

### Docker Pull

```sh
docker pull peakimages/alpine:3.24.4-v0.1.0
```

> [!NOTE]
> The layers of the image are compressed with zstd, pulling it needs Docker Engine 23.0 or later.

### Dockerfile

```dockerfile
FROM peakimages/alpine:3.24.4-builder-v0.1.0 AS build
RUN apk add --no-cache build-base
COPY main.c .
RUN gcc -O2 -o /app main.c

FROM peakimages/alpine:3.24.4-v0.1.0
COPY --from=build /app /usr/local/bin/app
ENTRYPOINT ["/usr/local/bin/app"]
```

Any other program dynamically linked against musl works the same way, such as Go built with cgo or Rust built for a `musl` target. A statically linked program needs no musl, it runs on [peakimages/static](https://github.com/peakimages/static).

## Available Image Variations

All tags follow this pattern, `runtime` leaves out `-{{variant}}`:

```sh
peakimages/alpine:{{alpine-version}}-{{variant}}-v{{image-version}}
```

| Flavor  | Variant   | Best For                                                                                        | Example                                   |
| ------- | --------- | ----------------------------------------------------------------------------------------------- | ----------------------------------------- |
| default | `runtime` | Programs dynamically linked against musl, as the final stage of an image                        | `peakimages/alpine:3.24.4-v0.1.0`         |
| default | `builder` | Build stages that compile on Alpine with musl and `build-base`, the `build-essential` of Alpine | `peakimages/alpine:3.24.4-builder-v0.1.0` |

### Contents

| Path                                 | Content                                                                                          | Variants             |
| ------------------------------------ | ------------------------------------------------------------------------------------------------ | -------------------- |
| `/lib/ld-musl-*.so.1`                | musl, the C library and its loader                                                               | `runtime`, `builder` |
| `/etc/ssl/certs/ca-certificates.crt` | CA bundle, from Alpine `ca-certificates-bundle`                                                  | `runtime`, `builder` |
| `/etc/passwd`, `/etc/group`          | The users `root`, `nobody` and `nonroot` (65532), in `builder` next to the other users of Alpine | `runtime`, `builder` |
| `/home/nonroot`, `/tmp`              | Home of `nonroot`, and a temporary directory every user can write                                | `runtime`, `builder` |
| `/bin/sh`, `/sbin/apk`               | BusyBox, apk, OpenSSL and the rest of the minirootfs, running as `root`                          | `builder`            |

### Tags

| Tag                              | Meaning                                                                       |
| -------------------------------- | ----------------------------------------------------------------------------- |
| `3.24.4-v0.1.0`                  | Immutable: Alpine 3.24.4 built as image v0.1.0, never rebuilt                 |
| `3.24.4`, `3.24`, `3`            | Newest release of that Alpine patch, minor or major version                   |
| `3.23`, `3.22`                   | Newest release of an older Alpine line that Alpine still supports             |
| `latest`                         | Newest release                                                                |
| `preview`                        | Newest prerelease, like `3.24.4-v0.2.0-beta.1`, until its release replaces it |
| `latest-builder`, `3.24-builder` | Every tag above for the `builder` variant, with `-builder` after it           |

### Registries

| 📦 Registry                                                                             | 🐳 Image                                                                                                                    |
| --------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------- |
| [Docker Hub](https://hub.docker.com/r/peakimages/alpine)                                | ![peakimages/alpine](https://img.shields.io/github/v/release/peakimages/alpine?label=peakimages%2Falpine)                   |
| [GitHub Container Registry](https://github.com/peakimages/alpine/pkgs/container/alpine) | ![ghcr.io/peakimages/alpine](https://img.shields.io/github/v/release/peakimages/alpine?label=ghcr.io%2Fpeakimages%2Falpine) |

## Configuration

The image sets these environment variables, override them with `ENV` in your Dockerfile, `-e` or the `environment` section of a docker compose service.

| Variable        | Default                              | Meaning                                                  |
| --------------- | ------------------------------------ | -------------------------------------------------------- |
| `SSL_CERT_FILE` | `/etc/ssl/certs/ca-certificates.crt` | CA bundle for HTTPS                                      |
| `SSL_CERT_DIR`  | `/etc/ssl/certs`                     | Directory of CA files trusted along with `SSL_CERT_FILE` |

## Attestations

Every image carries an SBOM and a provenance attestation.

The SBOM lists the Alpine packages of the image:

```sh
docker buildx imagetools inspect peakimages/alpine:latest --format '{{ json .SBOM }}'
```

The provenance records how the image was built:

```sh
docker buildx imagetools inspect peakimages/alpine:latest --format '{{ json .Provenance }}'
```

A scanner lists the same packages:

```sh
syft peakimages/alpine:latest
grype peakimages/alpine:latest
trivy image peakimages/alpine:latest
```

## Releases

Every Alpine patch and every newer package becomes a patch version of the image, every new Alpine branch a minor version with a new line. A check for them runs every two hours.

The image version follows semantic versioning independently of Alpine, a tag is `<Alpine version>-v<image version>`, such as `3.24.4-v0.1.0`. Every release is listed in [CHANGELOG.md](CHANGELOG.md).

## Trademarks

This image is built and published by PeakImages. All third-party product names, logos and trademarks are the property of their respective owners and are used solely for identification. PeakImages claims no interest in those marks, and no affiliation, sponsorship or endorsement is implied.
