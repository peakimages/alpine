# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [v3.25.0-v0.2.0] - 2026-12-04

### Added

- Alpine 3.25 line with v3.25.0, Alpine supports it until 2028-11-01

### Changed

- The `latest` and `3` tags from the Alpine 3.24 line to the 3.25 line, see its [release notes](https://alpinelinux.org/posts/alpine-3.25.0-released/)
- `alpine` image of the `build` stage from 3.24.4 to 3.25.0

## [v3.24.4-v0.1.0] - 2026-12-02

### Added

- Minimal, hardened Alpine Linux base image from the official minirootfs
  - The `runtime` variant runs as the `nonroot` user `65532` without a shell or package manager, the `builder` variant has BusyBox and apk and runs as root
  - The packages are always current, upgraded to their newest version in the Alpine branch between Alpine releases
  - The platforms are `amd64`, `arm64`, `arm/v7`, `arm/v6`, `386`, `riscv64`, `ppc64le`, `s390x` and `loong64`
- Alpine 3.24 line with v3.24.4, Alpine supports it until 2028-06-01
- Alpine 3.23 line with v3.23.8, Alpine supports it until 2027-11-01
- Alpine 3.22 line with v3.22.8, Alpine supports it until 2027-05-01
