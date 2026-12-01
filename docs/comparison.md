# Comparison with other Alpine images

`peakimages/alpine` compared to the official `alpine` image and Docker Hardened Images, all Alpine 3.24.

|                                         | `peakimages/alpine`        | `peakimages/alpine` (`builder`) | `alpine`                   | `dhi.io/alpine-base`                    | `dhi.io/alpine-base` (`dev`)            |
| --------------------------------------- | -------------------------- | ------------------------------- | -------------------------- | --------------------------------------- | --------------------------------------- |
| Built from                              | Alpine minirootfs          | Alpine minirootfs               | Alpine minirootfs          | Docker's Alpine packages                | Docker's Alpine packages                |
| Rootless                                | ✅                         | ❌ (`nonroot` present)          | ❌                         | ✅                                      | ❌ (`nonroot` present)                  |
| User                                    | 65532 (nonroot)            | root                            | root                       | 65532 (nonroot)                         | root                                    |
| No login to pull                        | ✅                         | ✅                              | ✅                         | ❌                                      | ❌                                      |
| No shell                                | ✅                         | ❌ (BusyBox)                    | ❌ (BusyBox)               | ❌ (BusyBox)                            | ❌ (BusyBox)                            |
| No package manager                      | ✅                         | ❌ (apk)                        | ❌ (apk)                   | ✅                                      | ❌ (apk)                                |
| Packages                                | 4                          | 16                              | 16                         | 7                                       | 10                                      |
| Package updates between Alpine releases | ✅                         | ✅                              | ❌                         | ✅                                      | ✅                                      |
| SBOM and provenance                     | ✅ (SPDX, SLSA provenance) | ✅ (SPDX, SLSA provenance)      | ✅ (SPDX, SLSA provenance) | ✅ (SPDX, SLSA provenance, VEX, signed) | ✅ (SPDX, SLSA provenance, VEX, signed) |
| Compressed[^1]                          | 0.54 MB                    | 3.61 MB                         | 3.85 MB                    | 3.32 MB                                 | 3.56 MB                                 |
| Platforms                               | 9                          | 9                               | 8                          | 2                                       | 2                                       |

[^1]: Measured for `linux/amd64` on 2026-12-01.
