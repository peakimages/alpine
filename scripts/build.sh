#!/usr/bin/env bash
set -euo pipefail

OPTION="$*"
IMAGE="${1:-peakimages/alpine:local}"
PLATFORM="${PLATFORM:-}"
VARIANT="${VARIANT:-runtime}"
ALPINE_VERSION="${ALPINE_VERSION:-}"

BOLD=$'\033[1m' GREEN=$'\033[32m' RED=$'\033[31m' RESET=$'\033[0m'

ok() { printf '  %s✔%s %s\n' "$GREEN" "$RESET" "$*"; }
die() {
	printf '  %s✖%s %s\n' "$RED" "$RESET" "$*" >&2
	exit 1
}

cd "$(dirname "$0")/.."

main() {
	[[ "$OPTION" =~ ^([^-][^[:space:]]*)?$ ]] || die "'$OPTION' is not an option, expected an image or none"
	[[ "$VARIANT" =~ ^(runtime|builder)$ ]] || die "VARIANT is '$VARIANT', expected runtime or builder"
	build
}

build() {
	local image_version
	[ -z "${CI:-}" ] || die "scripts/build.sh is for local builds, CI builds with docker/build-push-action"
	image_version="$(scripts/plan-version.sh --build)"
	docker buildx build ${PLATFORM:+--platform "$PLATFORM"} ${ALPINE_VERSION:+--build-arg ALPINE_VERSION="$ALPINE_VERSION"} --build-arg IMAGE_VERSION="$image_version" \
		--target "$VARIANT" --provenance mode=max --sbom true --load --tag "$IMAGE" src
	ok "$IMAGE is the $VARIANT variant of Alpine ${ALPINE_VERSION:-$(sed -n 's/^ARG ALPINE_VERSION=//p' src/Dockerfile)}, built for ${PLATFORM:-the platform of the Docker host} with image version $BOLD$image_version$RESET"
}

main
