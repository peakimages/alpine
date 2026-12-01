#!/bin/sh
set -eu

PIN_FILE="${1:-}"
PLATFORM="${2:-}"
ROOT_DIR=/minirootfs

die() {
	echo "verify: $*" >&2
	exit 1
}

cd "$(dirname "$0")"

main() {
	[ "$#" = 2 ] || die "usage: verify.sh PIN_FILE PLATFORM"
	import_key
	check_download
	unpack
	echo "verify: the minirootfs of Alpine $(pin version) for $PLATFORM matches size, SHA-256 and the signature of $(pin signing_key)"
}

import_key() {
	sed '1,/^$/d; /^=/,$d' alpine.asc | base64 -d > alpine.gpg || die "could not read the key in alpine.asc"
}

check_download() {
	[ -n "$(pin url)" ] || die "$PIN_FILE pins no minirootfs of Alpine $(pin version) for $PLATFORM"
	file="$(pin url | sed 's|.*/||')"
	size="$(wc -c < "$file" | tr -d ' ')"
	[ "$size" = "$(pin size)" ] || die "$file has $size bytes, expected $(pin size)"
	[ "$(sha256sum "$file" | cut -d ' ' -f 1)" = "$(pin sha256)" ] || die "SHA-256 of $file does not match $PIN_FILE"
	gpgv --keyring ./alpine.gpg --status-fd 1 "$file.asc" "$file" 2> /dev/null | grep -q "^\[GNUPG:\] VALIDSIG $(pin signing_key) " \
		|| die "$file is not signed by $(pin signing_key)"
}

unpack() {
	mkdir "$ROOT_DIR"
	tar -xzpf "$file" -C "$ROOT_DIR" --numeric-owner
}

pin() {
	jq -r --arg platform "$PLATFORM" --arg field "$1" '.[$field] // .platforms[$platform][$field] // empty' "$PIN_FILE"
}

main "$@"
