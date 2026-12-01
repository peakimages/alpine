#!/usr/bin/env bash
set -euo pipefail

OPTION="$*"
IMAGE="${1:-}"
VARIANT="${VARIANT:-runtime}"
CONTAINER=alpine-test
WORK_DIR="$(mktemp -d)"

BOLD=$'\033[1m' GREEN=$'\033[32m' RED=$'\033[31m' RESET=$'\033[0m'

heading() { printf '\n  %s%s%s\n' "$BOLD" "$*" "$RESET"; }
ok() { printf '  %s✔%s %s\n' "$GREEN" "$RESET" "$*"; }
die() {
	printf '  %s✖%s %s\n' "$RED" "$RESET" "$*" >&2
	exit 1
}

cd "$(dirname "$0")/.."
trap cleanup EXIT

main() {
	[[ "$OPTION" =~ ^[^-][^[:space:]]*$ ]] || die "'$OPTION' is not an option, expected an image"
	[[ "$VARIANT" =~ ^(runtime|builder)$ ]] || die "VARIANT is '$VARIANT', expected runtime or builder"
	heading "Testing $IMAGE"
	read_platform
	read_files
	check_version
	check_packages
	check_upgrades
	check_programs
	check_users
	check_modes
	check_links
	heading "Container"
	check_musl
	check_variant
	heading "All tests passed for $IMAGE"
}

read_platform() {
	platform="$(docker image inspect -f '{{.Os}}/{{.Architecture}}{{with .Variant}}/{{.}}{{end}}' "$IMAGE" 2> /dev/null)" || die "$IMAGE is not a local image, build it first"
	platform="${platform%/v8}"
	ok "$IMAGE is built for $platform"
}

read_files() {
	docker create --platform "$platform" --name "$CONTAINER" "$IMAGE" /none > /dev/null
	docker export "$CONTAINER" > "$WORK_DIR/rootfs.tar"
	tar -tvf "$WORK_DIR/rootfs.tar" --numeric-owner | awk '{
		owner = ($2 ~ /\//) ? $2 : $3 "/" $4
		target = ""
		if (index($0, " -> ")) { target = substr($0, index($0, " -> ") + 4); sub(/ -> .*/, "") }
		path = $NF; sub(/\/$/, "", path)
		print $1, owner, "/" path, target
	}' | grep -vE ' /(\.dockerenv|dev|proc|sys|etc/(hostname|hosts|resolv\.conf|mtab))(/| |$)' > "$WORK_DIR/files.txt"
	read_file /lib/apk/db/installed | package_versions > "$WORK_DIR/installed.txt"
}

check_version() {
	version="$(read_file /etc/alpine-release)"
	grep -qxF "VERSION_ID=$version" <(read_file /usr/lib/os-release) || die "/etc/os-release does not name Alpine $version of /etc/alpine-release"
	pin="$(jq -c --arg version "$version" --arg platform "$platform" '.alpine[] | select(.version == $version) | .platforms[$platform] // empty' src/upstream.json)"
	[ -n "$pin" ] || die "/etc/alpine-release names Alpine $version, src/upstream.json pins no minirootfs of it for $platform"
	ok "/etc/alpine-release and /etc/os-release name Alpine $version, which src/upstream.json pins for $platform"
}

check_packages() {
	local expected="alpine-keys alpine-release ca-certificates-bundle musl"
	[ "$VARIANT" = runtime ] || expected="$(tar -xzOf "$(download)" ./lib/apk/db/installed | package_versions | cut -d ' ' -f 1 | sort | paste -sd ' ' -)"
	[ "$(cut -d ' ' -f 1 "$WORK_DIR/installed.txt" | sort | paste -sd ' ' -)" = "$expected" ] \
		|| die "the apk database lists $(cut -d ' ' -f 1 "$WORK_DIR/installed.txt" | paste -sd ' ' -), expected $expected"
	ok "the apk database lists exactly the packages of the $VARIANT variant: $expected"
}

check_upgrades() {
	local package pinned installed
	while read -r package installed; do
		pinned="$(jq -r --arg package "$package" '.upgrades[$package] // empty' <<< "$pin")"
		[ -n "$pinned" ] || pinned="$(tar -xzOf "$(download)" ./lib/apk/db/installed | package_versions | awk -v name="$package" '$1 == name { print $2 }')"
		[ "$installed" = "$pinned" ] || die "$package is $installed, src/upstream.json and the minirootfs pin $pinned"
	done < "$WORK_DIR/installed.txt"
	ok "every package has the version of the minirootfs or the newer one src/upstream.json pins for $platform"
}

check_programs() {
	local path present="/etc/ssl/certs/ca-certificates.crt" absent="/bin/sh /bin/busybox /sbin/apk /usr/bin/ssl_client /usr/lib/libssl.so.3 /usr/lib/libcrypto.so.3 /etc/shadow"
	[ "$VARIANT" = runtime ] || present="$present /bin/sh /bin/busybox /sbin/apk /usr/bin/ssl_client" absent=""
	for path in $present; do
		has "$path" || die "$path is missing from the $VARIANT variant"
	done
	for path in $absent; do
		! has "$path" || die "$path is in the $VARIANT variant, expected it gone"
	done
	[ "$(read_file /etc/ssl/certs/ca-certificates.crt | grep -c 'BEGIN CERTIFICATE')" -gt 100 ] || die "the CA bundle holds fewer than 100 certificates"
	ok "the $VARIANT variant has ${present// /, }${absent:+ and none of ${absent// /, }}"
}

check_users() {
	local home
	grep -qxF 'nonroot:x:65532:65532:nonroot:/home/nonroot:/sbin/nologin' <(read_file /etc/passwd) || die "/etc/passwd has no nonroot user 65532 with the home /home/nonroot"
	grep -qxF 'nonroot:x:65532:' <(read_file /etc/group) || die "/etc/group has no nonroot group 65532"
	home="$(awk '$3 == "/home/nonroot" { print $1, $2 }' "$WORK_DIR/files.txt")"
	[ "$home" = "drwxr-xr-x 65532/65532" ] || die "/home/nonroot is '$home', expected drwxr-xr-x 65532/65532"
	ok "nonroot 65532:65532 owns its home /home/nonroot with mode 755"
}

check_modes() {
	local found
	found="$(awk '$1 !~ /^l/ && (substr($1, 6, 1) == "w" || substr($1, 9, 1) == "w" || $2 !~ /^0\//) && !($3 ~ /^\/(var\/)?tmp$/ && $1 == "drwxrwxrwt") && !($3 == "/home/nonroot")' "$WORK_DIR/files.txt")"
	[ -z "$found" ] || die "files a user other than root owns or can write: $(head -n 3 <<< "$found" | paste -sd ';' -)"
	found="$(awk '$1 !~ /^l/ && $1 ~ /[sS]/' "$WORK_DIR/files.txt")"
	[ -z "$found" ] || die "files with setuid or setgid: $(head -n 3 <<< "$found" | paste -sd ';' -)"
	ok "only /tmp (1777) and /home/nonroot (65532) are writable for users other than root, nothing is setuid or setgid"
}

check_links() {
	local dangling
	dangling="$(awk '
		FNR == NR { if ($1 !~ /^l/) exists[$3]; else link[$3] = $4; next }
		END {
			for (path in link) exists[path]
			for (path in link) {
				target = link[path]; seen = 0
				while (target != "" && seen++ < 10) {
					if (target !~ /^\//) { base = path; sub(/\/[^\/]*$/, "", base); target = base "/" target }
					n = split(target, part, "/"); out = ""
					for (i = 1; i <= n; i++) { if (part[i] == "" || part[i] == ".") continue; if (part[i] == "..") sub(/\/[^\/]*$/, "", out); else out = out "/" part[i] }
					if (!(out in exists)) { print path " -> " link[path]; break }
					if (!(out in link)) break
					path = out; target = link[out]
				}
			}
		}' "$WORK_DIR/files.txt" "$WORK_DIR/files.txt")"
	[ -z "$dangling" ] || die "dangling links: $(head -n 3 <<< "$dangling" | paste -sd ';' -)"
	ok "every link points at a file of the image"
}

check_musl() {
	local loader printed
	loader="$(awk '$3 ~ /^\/lib\/ld-musl-.*\.so\.1$/ { print $3 }' "$WORK_DIR/files.txt")"
	[ -n "$loader" ] || die "the image has no musl loader in /lib"
	printed="$(docker run --rm --platform "$platform" --entrypoint "$loader" "$IMAGE" 2>&1 || true)"
	[[ "$printed" == "musl libc ("*")"$'\n'"Version "* ]] || die "$loader does not run: $(head -n 1 <<< "$printed")"
	ok "$loader runs and reports $(head -n 2 <<< "$printed" | paste -sd ' ' -)"
}

check_variant() {
	local found
	if [ "$VARIANT" = runtime ]; then
		docker run --rm --platform "$platform" "$IMAGE" /bin/sh -c true > /dev/null 2>&1 && die "the runtime variant ran /bin/sh"
		tar -xzOf "$(download)" ./bin/busybox > "$WORK_DIR/busybox"
		chmod 0755 "$WORK_DIR/busybox"
		found="$(docker run --rm --platform "$platform" -v "$WORK_DIR/busybox:/busybox:ro" --entrypoint /busybox "$IMAGE" \
			sh -c '/busybox id -u; /busybox touch /tmp/file "$HOME/file" && echo writable; /busybox touch /etc/file 2> /dev/null || echo read-only')"
		[ "$found" = $'65532\nwritable\nread-only' ] || die "BusyBox on the runtime variant reports ${found//$'\n'/;}, expected 65532;writable;read-only"
		ok "the runtime variant runs no shell, BusyBox of the minirootfs runs on it as 65532, writes /tmp and /home/nonroot and not /etc"
		return
	fi
	[ "$(docker run --rm --platform "$platform" "$IMAGE" id -u) $(docker run --rm --platform "$platform" --user root:root "$IMAGE" id -un)" = "0 root" ] \
		|| die "the builder variant does not run as root, or --user root:root does not resolve"
	docker run --rm --platform "$platform" "$IMAGE" sh -c 'apk add --quiet --no-cache curl && curl -sSf -o /dev/null https://dl-cdn.alpinelinux.org/alpine/' > /dev/null \
		|| die "apk add curl or a request over TLS with the CA bundle failed"
	[ "$(docker run --rm --platform "$platform" --user 65532:65532 "$IMAGE" sh -c 'cd && pwd && touch file && id -un')" = $'/home/nonroot\nnonroot' ] \
		|| die "the nonroot user cannot use its home /home/nonroot"
	ok "the builder variant runs as root, also with --user root:root, apk add installs curl and curl reaches dl-cdn.alpinelinux.org over TLS"
	ok "the nonroot user 65532 works in its home /home/nonroot"
}

download() {
	local url
	url="$(jq -r .url <<< "$pin")"
	[ -f "$WORK_DIR/minirootfs.tar.gz" ] || curl --proto '=https' --tlsv1.2 -sSf --retry 3 -o "$WORK_DIR/minirootfs.tar.gz" "$url" || die "could not download $url"
	[ "$(sha256sum "$WORK_DIR/minirootfs.tar.gz" | cut -d ' ' -f 1)" = "$(jq -r .sha256 <<< "$pin")" ] || die "the download of $url does not match src/upstream.json"
	echo "$WORK_DIR/minirootfs.tar.gz"
}

read_file() {
	tar -xOf "$WORK_DIR/rootfs.tar" "${1#/}"
}

has() {
	awk -v path="$1" '$3 == path { found = 1 } END { exit !found }' "$WORK_DIR/files.txt"
}

package_versions() {
	awk '/^P:/ { name = substr($0, 3) } /^V:/ { print name, substr($0, 3) }'
}

cleanup() {
	docker rm -f "$CONTAINER" > /dev/null 2>&1 || true
	rm -rf "$WORK_DIR"
}

main
