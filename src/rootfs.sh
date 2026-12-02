#!/bin/sh
set -eu

PIN_FILE=/src/alpine.json
BUILDER_DIR=/minirootfs
RUNTIME_DIR=/rootfs
RUNTIME_PACKAGES="alpine-keys,alpine-release,ca-certificates-bundle,musl"

die() {
	echo "rootfs: $*" >&2
	exit 1
}

main() {
	upgrade_packages
	create_runtime
	create_users
	create_directories
	remove_write_permissions
	echo "rootfs: the runtime and builder variants of Alpine $ALPINE_VERSION for $TARGETPLATFORM are assembled"
}

upgrade_packages() {
	jq -r --arg platform "$TARGETPLATFORM" '.platforms[$platform].upgrades // {} | to_entries[] | "\(.key)=\(.value)"' "$PIN_FILE" > /src/upgrades.txt
	[ -s /src/upgrades.txt ] || return 0
	cp "$BUILDER_DIR/etc/apk/world" /src/world
	run_apk "$BUILDER_DIR" add < /src/upgrades.txt
	cp /src/world "$BUILDER_DIR/etc/apk/world"
	apk --root "$BUILDER_DIR" info -v 2> /dev/null > /src/installed.txt
	while IFS='=' read -r package version; do
		grep -qxF "$package-$version" /src/installed.txt || die "$package is not $version after the upgrade"
	done < /src/upgrades.txt
	rm -f "$BUILDER_DIR/lib/apk/db/lock"
	find "$BUILDER_DIR/var/cache/apk" -mindepth 1 -delete
	echo "rootfs: upgraded $(paste -sd ' ' /src/upgrades.txt)"
}

create_runtime() {
	cp -a "$BUILDER_DIR" "$RUNTIME_DIR"
	echo "$RUNTIME_PACKAGES" | tr ',' '\n' > /src/keep.txt
	run_apk "$RUNTIME_DIR" add --no-network < /src/keep.txt
	grep -vxF -f /src/keep.txt "$RUNTIME_DIR/etc/apk/world" | run_apk "$RUNTIME_DIR" del --no-network
	sed -n 's/^P://p' "$RUNTIME_DIR/lib/apk/db/installed" | sort > /src/packages.txt
	sort /src/keep.txt | cmp -s - /src/packages.txt || die "the runtime variant has $(paste -sd , /src/packages.txt), expected $RUNTIME_PACKAGES"
	find "$RUNTIME_DIR" -type l | while read -r link; do
		[ "$(readlink "$link")" != /bin/busybox ] || rm "$link"
	done
	rm -rf "$RUNTIME_DIR/etc/shadow" "$RUNTIME_DIR/lib/apk/db/lock" "$RUNTIME_DIR/var/cache/apk"
}

create_users() {
	printf '%s:/sbin/nologin\n' root:x:0:0:root:/root nobody:x:65534:65534:nobody:/ nonroot:x:65532:65532:nonroot:/home/nonroot > "$RUNTIME_DIR/etc/passwd"
	printf '%s:\n' root:x:0 nobody:x:65534 nonroot:x:65532 > "$RUNTIME_DIR/etc/group"
	echo "nonroot:x:65532:65532:nonroot:/home/nonroot:/sbin/nologin" >> "$BUILDER_DIR/etc/passwd"
	echo "nonroot:x:65532:" >> "$BUILDER_DIR/etc/group"
	echo "nonroot:!::0:::::" >> "$BUILDER_DIR/etc/shadow"
}

create_directories() {
	for root in "$RUNTIME_DIR" "$BUILDER_DIR"; do
		install -d -m 0755 -o 65532 -g 65532 "$root/home/nonroot"
		install -d -m 1777 "$root/tmp"
	done
}

remove_write_permissions() {
	find "$BUILDER_DIR" "$RUNTIME_DIR" ! -type l ! -perm -1000 \( -perm -0020 -o -perm -0002 \) -exec chmod go-w {} +
}

run_apk() {
	root="$1"
	shift
	xargs apk --root "$root" --no-cache --no-logfile --no-scripts --quiet "$@" > /dev/null || die "apk $* failed for $root"
}

main
