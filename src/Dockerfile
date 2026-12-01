# syntax=docker/dockerfile:1.29.0@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
# https://github.com/moby/buildkit/releases/tag/dockerfile%2F1.29.0

# Set by scripts/check-upstream.sh
ARG ALPINE_VERSION=3.24.4

# Dependencies
# https://hub.docker.com/_/alpine/tags?name=3.24.4
ARG BASE_IMAGE=alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf

# Set by the build workflow
ARG IMAGE_VERSION
ARG SOURCE_DATE_EPOCH
ARG CREATED
ARG REVISION

FROM --platform=${BUILDPLATFORM} ${BASE_IMAGE} AS verify

ARG ALPINE_VERSION

# gpgv and jq are only used to check the minirootfs, so they are not pinned to a specific version
# hadolint ignore=DL3018
RUN apk add --no-cache gpgv jq

WORKDIR /src
COPY --chmod=0644 upstream.json alpine.asc verify.sh ./
RUN jq --arg version "$ALPINE_VERSION" '.alpine[] | select(.version == $version)' upstream.json > alpine.json

FROM verify AS build-minirootfs

ARG BUILDPLATFORM

RUN url="$(jq -r --arg platform "$BUILDPLATFORM" '.platforms[$platform].url // empty' alpine.json)" \
    && wget -q "$url" \
    && wget -q "$url.asc" \
    && sh verify.sh alpine.json "$BUILDPLATFORM"

FROM verify AS target-minirootfs

ARG TARGETPLATFORM

RUN url="$(jq -r --arg platform "$TARGETPLATFORM" '.platforms[$platform].url // empty' alpine.json)" \
    && wget -q "$url" \
    && wget -q "$url.asc" \
    && sh verify.sh alpine.json "$TARGETPLATFORM" \
    && jq -r --arg platform "$TARGETPLATFORM" '.platforms[$platform].upgrades // {} | to_entries[] | "\(.key)=\(.value)"' alpine.json > upgrades.txt

# apk installs the packages of the target platform without running them, so no build runs under QEMU
FROM --platform=${BUILDPLATFORM} scratch AS rootfs

COPY --from=build-minirootfs /minirootfs/ /
COPY --from=target-minirootfs /minirootfs/ /rootfs/builder/

ARG ALPINE_VERSION
ARG TARGETPLATFORM

WORKDIR /src
COPY --from=target-minirootfs /src/upgrades.txt ./
COPY --chmod=0644 rootfs.sh ./
RUN sh /src/rootfs.sh

FROM scratch AS base

ARG ALPINE_VERSION
ARG IMAGE_VERSION
ARG CREATED
ARG REVISION

LABEL org.opencontainers.image.title="Alpine" \
    org.opencontainers.image.description="Minimal, hardened and secure Alpine Linux Docker image." \
    org.opencontainers.image.revision="${REVISION}" \
    org.opencontainers.image.created="${CREATED}" \
    org.opencontainers.image.licenses="AGPL-3.0-or-later" \
    org.opencontainers.image.authors="PeakImages" \
    org.opencontainers.image.vendor="PeakImages" \
    org.opencontainers.image.url="https://hub.docker.com/r/peakimages/alpine" \
    org.opencontainers.image.documentation="https://github.com/peakimages/alpine#readme" \
    org.opencontainers.image.source="https://github.com/peakimages/alpine" \
    org.opencontainers.image.base.name="" \
    org.opencontainers.image.base.digest="" \
    dev.peakimages.image.version="${IMAGE_VERSION}" \
    dev.peakimages.image.upstream.version="${ALPINE_VERSION}" \
    dev.peakimages.image.distro="alpine-${ALPINE_VERSION%.*}" \
    dev.peakimages.image.flavor=""

ENV PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt \
    SSL_CERT_DIR=/etc/ssl/certs

FROM base AS builder

ARG ALPINE_VERSION
ARG IMAGE_VERSION

COPY --from=rootfs /rootfs/builder/ /

LABEL org.opencontainers.image.version="${ALPINE_VERSION}-builder-v${IMAGE_VERSION}" \
    dev.peakimages.image.variant="builder" \
    dev.peakimages.image.shell="busybox" \
    dev.peakimages.image.package-manager="apk"

CMD ["/bin/sh"]

FROM base AS runtime

ARG ALPINE_VERSION
ARG IMAGE_VERSION

COPY --from=rootfs /rootfs/runtime/ /

LABEL org.opencontainers.image.version="${ALPINE_VERSION}-v${IMAGE_VERSION}" \
    dev.peakimages.image.variant="runtime" \
    dev.peakimages.image.shell="" \
    dev.peakimages.image.package-manager=""

WORKDIR /home/nonroot
USER 65532:65532
