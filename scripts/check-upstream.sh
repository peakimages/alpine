#!/usr/bin/env bash
set -euo pipefail

OPTION="$*"
MIRROR=https://dl-cdn.alpinelinux.org/alpine
PLATFORMS="linux/amd64=x86_64,linux/arm64=aarch64,linux/arm/v7=armv7,linux/arm/v6=armhf,linux/386=x86,linux/ppc64le=ppc64le,linux/s390x=s390x,linux/riscv64=riscv64,linux/loong64=loongarch64"
SIGNING_KEY=0482D84022F52DF1C4E7CD43293ACD0907D9495A
BODY_FILE="${BODY_FILE:-/dev/null}"
PULL_REQUEST_FILE="${PULL_REQUEST_FILE:-/dev/null}"
VERSION_FILE=release.json
CHANGE_DIRECTORY=.changes
WORK_DIR="$(mktemp -d)"

BOLD=$'\033[1m' BLUE=$'\033[34m' GREEN=$'\033[32m' YELLOW=$'\033[33m' RED=$'\033[31m' RESET=$'\033[0m'

info() { printf '  %sℹ%s %s\n' "$BLUE" "$RESET" "$*"; }
ok() { printf '  %s✔%s %s\n' "$GREEN" "$RESET" "$*"; }
warn() { printf '  %s⚠%s %s\n' "$YELLOW" "$RESET" "$*"; }
die() {
	printf '  %s✖%s %s\n' "$RED" "$RESET" "$*" >&2
	exit 1
}

cd "$(dirname "$0")/.."
trap 'rm -rf "$WORK_DIR"' EXIT

main() {
	[ -z "$OPTION" ] || die "'$OPTION' is not an option, expected none"
	command -v docker > /dev/null || die "docker is not installed, src/verify.sh checks the signatures in the alpine image BASE_IMAGE pins"
	read_newest_release
	select_lines
	pin_lines
	compare_with_pinned
	check_unreleased
	write_upstream_json
	verify_minirootfs
	update_dockerfile
	write_notes
	write_pull_request
	update_version
	update_changelog
}

read_newest_release() {
	fetch "$WORK_DIR/releases.json" https://alpinelinux.org/releases.json
	jq -r '.release_branches[] | select(.rel_branch | test("^v[0-9]+\\.[0-9]+$"))
		| [.rel_branch, ([.releases[]?.version | select(test("^[0-9]+\\.[0-9]+\\.[0-9]+$"))] | sort_by(split(".") | map(tonumber)) | last // ""), .eol_date // ""]
		| select(.[1] != "") | join(" ")' "$WORK_DIR/releases.json" | sort -V > "$WORK_DIR/branches.txt"
	[ -s "$WORK_DIR/branches.txt" ] || die "alpinelinux.org/releases.json lists no Alpine release"
	releases="$(jq -r '.release_branches[].releases[]?.version | select(test("^[0-9]+\\.[0-9]+\\.[0-9]+$"))' "$WORK_DIR/releases.json")"
	read -r newest newest_version _ < <(tail -n 1 "$WORK_DIR/branches.txt")
	info "alpinelinux.org lists Alpine $BOLD$newest_version$RESET as the newest release of $newest"
}

select_lines() {
	local pinned name branch version eol
	pinned="v$(jq -r '.alpine.latest.version | split(".")[:2] | join(".")' src/upstream.json)"
	[ "$pinned" = "$newest" ] || info "Alpine $newest is the newest branch, latest leaves $pinned, which becomes a line of its own"
	: > "$WORK_DIR/lines.txt"
	while read -r name branch; do
		version="" eol=""
		read -r version eol < <(awk -v branch="$branch" '$1 == branch { print $2, $3 }' "$WORK_DIR/branches.txt") || true
		[ -n "$version" ] || die "alpinelinux.org/releases.json lists no release of Alpine $branch, src/upstream.json pins it as $name"
		if [ "$name" != latest ] && [[ ! "$eol" > "$(date -u +%F)" ]]; then
			warn "Alpine $branch reached its end of life on $eol, src/upstream.json drops the line $name"
			continue
		fi
		echo "$name $branch $version $eol" >> "$WORK_DIR/lines.txt"
	done < <(
		echo "latest $newest"
		{ jq -r '.alpine | keys[] | select(. != "latest")' src/upstream.json && echo "$pinned"; } | sort -uVr | awk -v newest="$newest" '$1 != newest { print $1, $1 }'
	)
}

pin_lines() {
	local name branch version
	while read -r name branch version _; do
		download_minirootfs
		read_package_upgrades
		jq -s --arg version "$version" --arg signing_key "$SIGNING_KEY" '{$version, $signing_key, platforms: (map({(.platform): del(.platform)}) | add)}' \
			"$WORK_DIR/$version-pins.jsonl" > "$WORK_DIR/$name.json"
	done < "$WORK_DIR/lines.txt"
}

download_minirootfs() {
	local entry platform arch file suffix
	: > "$WORK_DIR/$version.jsonl"
	for entry in ${PLATFORMS//,/ }; do
		platform="${entry%=*}" arch="${entry#*=}" file="alpine-minirootfs-$version-$arch.tar.gz"
		for suffix in "" .sha256 .asc; do
			fetch "$WORK_DIR/$file$suffix" "$MIRROR/$branch/releases/$arch/$file$suffix"
		done
		(cd "$WORK_DIR" && sha256sum -c "$file.sha256" > /dev/null) || die "$file has another SHA-256 than $file.sha256 lists"
		jq -nc --arg platform "$platform" --arg arch "$arch" --arg url "$MIRROR/$branch/releases/$arch/$file" \
			--argjson size "$(wc -c < "$WORK_DIR/$file" | tr -d ' ')" --arg sha256 "$(cut -d ' ' -f 1 "$WORK_DIR/$file.sha256")" \
			'{$platform, $arch, $url, $size, $sha256}' >> "$WORK_DIR/$version.jsonl"
	done
	ok "downloaded the minirootfs of Alpine $version for every platform, the SHA-256 matches the .sha256 file of Alpine"
}

read_package_upgrades() {
	local entry arch upgrades
	: > "$WORK_DIR/$version-pins.jsonl"
	while read -r entry; do
		arch="$(jq -r .arch <<< "$entry")"
		fetch "$WORK_DIR/$branch-$arch-APKINDEX.tar.gz" "$MIRROR/$branch/main/$arch/APKINDEX.tar.gz"
		tar -xzOf "$WORK_DIR/$branch-$arch-APKINDEX.tar.gz" APKINDEX | package_versions > "$WORK_DIR/$branch-$arch-index.txt"
		tar -xzOf "$WORK_DIR/$(jq -r '.url | sub(".*/"; "")' <<< "$entry")" ./lib/apk/db/installed | package_versions \
			| awk 'FILENAME == ARGV[1] { latest[$1] = $2; next } !($1 in latest) { print "missing", $1; next } latest[$1] != $2 { print $1, latest[$1] }' \
				"$WORK_DIR/$branch-$arch-index.txt" - > "$WORK_DIR/$version-$arch-upgrades.txt"
		! grep -q '^missing ' "$WORK_DIR/$version-$arch-upgrades.txt" || die "$(grep '^missing ' "$WORK_DIR/$version-$arch-upgrades.txt" | cut -d ' ' -f 2 | paste -sd ' ' -) of the minirootfs are not in $branch/main for $arch"
		jq -Rnc --argjson entry "$entry" '$entry + {upgrades: ([inputs | split(" ") | {(.[0]): .[1]}] | add // {})}' "$WORK_DIR/$version-$arch-upgrades.txt" >> "$WORK_DIR/$version-pins.jsonl"
	done < "$WORK_DIR/$version.jsonl"
	upgrades="$(cat "$WORK_DIR/$version"-*-upgrades.txt | sort -u | paste -sd , - | sed 's/,/, /g')"
	if [ -z "$upgrades" ]; then
		ok "every package of the minirootfs of Alpine $version is the newest version in $branch/main for every platform"
	else
		info "the minirootfs of Alpine $version has older packages than $branch/main, the image upgrades them: $upgrades"
	fi
}

compare_with_pinned() {
	local name
	while read -r name _; do
		jq --arg name "$name" '{($name): .}' "$WORK_DIR/$name.json"
	done < "$WORK_DIR/lines.txt" | jq -s --tab '{alpine: add}' > "$WORK_DIR/upstream.json"
	if [ "$(jq -S . src/upstream.json)" = "$(jq -S . "$WORK_DIR/upstream.json")" ]; then
		ok "src/upstream.json pins the newest Alpine release and packages of every line"
		exit 0
	fi
	jq -r --slurpfile old src/upstream.json '$old[0].alpine as $old | .alpine as $new
		| ([$new | keys_unsorted[] | select($old[.].version == null) | "added \(.) - \($new[.].version)"]
			+ [$new | keys_unsorted[] | select($old[.].version != null and $old[.].version != $new[.].version) | "bumped \(.) \($old[.].version) \($new[.].version)"]
			+ [$new | keys_unsorted[] | select($old[.].version == $new[.].version and $old[.] != $new[.]) | "upgraded \(.) \($new[.].version) \($new[.].version)"]
			+ [$old | keys_unsorted[] | select($new[.] == null) | "removed \(.) \($old[.].version) -"])[]' "$WORK_DIR/upstream.json" > "$WORK_DIR/changes.txt"
	bump="patch"
	! grep -qE '^(added|removed) ' "$WORK_DIR/changes.txt" || bump="minor"
	version="$(awk '$1 == "bumped" { print $4 }' "$WORK_DIR/changes.txt" | sort -V | tail -n 1)"
	if [ -n "$version" ]; then
		update="Alpine $version"
	elif grep -q '^removed ' "$WORK_DIR/changes.txt"; then
		update="the removal of the Alpine $(awk '$1 == "removed" { print substr($2, 2) }' "$WORK_DIR/changes.txt" | paste -sd , - | sed 's/,/, /g') line"
	else
		version="$(awk '$1 == "upgraded" { print $4 }' "$WORK_DIR/changes.txt" | sort -V | tail -n 1)"
		update="the new packages of Alpine $version"
	fi
	info "src/upstream.json pins older Alpine releases or packages, the update ships $update"
}

check_unreleased() {
	local current count
	current="$(git branch --show-current)"
	image_version="$(jq -r .stable.image "$VERSION_FILE")"
	new_image_version=
	if [[ "$current" =~ ^(next|release/v[0-9]+\.[0-9]+)$ ]]; then
		info "$current publishes prereleases only, the next one ships $update"
	elif [ "$image_version" = 0.0.0 ]; then
		info "$VERSION_FILE sets 0.0.0, the first release ships $update"
	else
		count="$(git ls-files "$CHANGE_DIRECTORY" | grep -c '\.md$' || true)"
		[ "$count" = 0 ] || die "$count change file(s) in $CHANGE_DIRECTORY/ would ship with $update, release them first with scripts/release.sh"
		new_image_version="$(next_version "$image_version" "$bump")"
	fi
}

write_upstream_json() {
	cp "$WORK_DIR/upstream.json" src/upstream.json
	ok "src/upstream.json pins $BOLD$(awk '{ print $1 " " $3 }' "$WORK_DIR/lines.txt" | paste -sd , - | sed 's/,/, /g')$RESET with url, size and SHA-256 of every minirootfs and the packages to upgrade"
}

verify_minirootfs() {
	local pins
	cp src/verify.sh src/alpine.asc "$WORK_DIR"
	read -ra pins <<< "$(awk '{ print $1 ".json" }' "$WORK_DIR/lines.txt" | paste -sd ' ' -)"
	docker run --rm -v "$WORK_DIR:/src" "$(sed -n 's/^ARG BASE_IMAGE=//p' src/Dockerfile)" sh -c 'apk add --no-cache gpgv jq > /dev/null || exit 1
		for pin; do
			for platform in $(jq -r ".platforms | keys[]" "/src/$pin"); do
				sh /src/verify.sh "$pin" "$platform" && rm -rf /minirootfs || exit 1
			done
		done' sh "${pins[@]}" > /dev/null || die "src/verify.sh rejects a minirootfs that src/upstream.json pins"
	ok "src/verify.sh accepts the minirootfs of every line and platform against the new pins and the signature of $SIGNING_KEY"
}

update_dockerfile() {
	local latest
	latest="$(jq -r .alpine.latest.version src/upstream.json)"
	sed -E "s|^ARG ALPINE_VERSION=.*|ARG ALPINE_VERSION=$latest|" src/Dockerfile > "$WORK_DIR/Dockerfile"
	cp "$WORK_DIR/Dockerfile" src/Dockerfile
	ok "src/Dockerfile sets ALPINE_VERSION $BOLD$latest$RESET"
}

write_notes() {
	local type name old new label upgrades
	: > "$WORK_DIR/Added.md"
	: > "$WORK_DIR/Changed.md"
	: > "$WORK_DIR/Removed.md"
	printf '## Changes\n\n' > "$BODY_FILE"
	while read -r type name old new; do
		label="Alpine"
		[ "$name" = latest ] || label="Alpine ${name#v}"
		upgrades="$(jq -r --arg name "$name" '[.alpine[$name].platforms[]?.upgrades | to_entries[] | "`\(.key)` \(.value)"] | unique | join(", ")' src/upstream.json)"
		case "$type" in
			added)
				printf -- '- Alpine %s line, Alpine supports it until %s\n' "${name#v}" "$(support_end "$name")" >> "$WORK_DIR/Added.md"
				printf -- '- Add the Alpine %s line with Alpine v%s\n' "${name#v}" "$new" >> "$BODY_FILE"
				;;
			bumped)
				printf -- '- %s from v%s to v%s, see %s\n' "$label" "$old" "$new" "$(release_notes "$old" "$new")" >> "$WORK_DIR/Changed.md"
				printf -- '- Bump %s version from v%s to v%s, see %s\n' "$label" "$old" "$new" "$(release_notes "$old" "$new")" >> "$BODY_FILE"
				;;
			upgraded)
				printf -- '- Packages of Alpine v%s\n' "$new" >> "$WORK_DIR/Changed.md"
				printf -- '- Bump the packages of Alpine v%s\n' "$new" >> "$BODY_FILE"
				;;
			removed)
				printf -- '- Alpine %s line, Alpine ended its support on %s\n' "${name#v}" "$(support_end "$name")" >> "$WORK_DIR/Removed.md"
				printf -- '- Remove the Alpine %s line, Alpine ended its support on %s\n' "${name#v}" "$(support_end "$name")" >> "$BODY_FILE"
				;;
		esac
		[ "$type" = removed ] || [ -z "$upgrades" ] || printf -- '  - Packages newer than the minirootfs: %s\n' "$upgrades" | tee -a "$BODY_FILE" >> "$WORK_DIR/$([ "$type" = added ] && echo Added || echo Changed).md"
	done < "$WORK_DIR/changes.txt"
	: > "$WORK_DIR/notes.md"
	for type in Added Changed Removed; do
		[ -s "$WORK_DIR/$type.md" ] || continue
		[ ! -s "$WORK_DIR/notes.md" ] || echo >> "$WORK_DIR/notes.md"
		printf '### %s\n\n' "$type" >> "$WORK_DIR/notes.md"
		cat "$WORK_DIR/$type.md" >> "$WORK_DIR/notes.md"
	done
}

write_pull_request() {
	local removed
	removed="$(awk '$1 == "removed" { print substr($2, 2) }' "$WORK_DIR/changes.txt" | head -n 1)"
	if grep -q '^bumped ' "$WORK_DIR/changes.txt"; then
		printf 'feat(release): bump Alpine version to v%s\nfeat/alpine-v%s\n' "$version" "$version" > "$PULL_REQUEST_FILE"
	elif [ -n "$removed" ]; then
		printf 'feat(release): remove the Alpine %s line\nfeat/alpine-v%s-removal\n' "$removed" "$removed" > "$PULL_REQUEST_FILE"
	else
		printf 'feat(release): bump the packages of Alpine v%s\nfeat/alpine-v%s-packages-%s\n' "$version" "$version" "$(sha256sum src/upstream.json | cut -c 1-8)" > "$PULL_REQUEST_FILE"
	fi
}

update_version() {
	[ -n "$new_image_version" ] || return 0
	[ "$new_image_version" != "$image_version" ] || return 0
	jq --tab --arg version "$new_image_version" '.stable.image = $version' "$VERSION_FILE" > "$WORK_DIR/release.json"
	cp "$WORK_DIR/release.json" "$VERSION_FILE"
	printf -- '- Bump image version from v%s to v%s, the merge publishes it\n' "$image_version" "$new_image_version" >> "$BODY_FILE"
	ok "$VERSION_FILE sets the stable version $image_version → $BOLD$new_image_version$RESET"
}

update_changelog() {
	local tag tags=""
	[ -n "$new_image_version" ] || return 0
	: > "$WORK_DIR/sections.md"
	for tag in $(release_tags); do
		{
			printf '## [%s] - %s\n\n' "$tag" "$(date +%Y-%m-%d)"
			cat "$WORK_DIR/notes.md"
			echo
		} >> "$WORK_DIR/sections.md"
		tags+="${tags:+, }## [$tag]"
	done
	awk -v sections="$WORK_DIR/sections.md" '
		/^## \[v/ && !added {
			while ((getline line < sections) > 0) print line
			added = 1
		}
		1
	' CHANGELOG.md > "$WORK_DIR/CHANGELOG.md"
	cp "$WORK_DIR/CHANGELOG.md" CHANGELOG.md
	ok "CHANGELOG.md lists $update under $BOLD$tags$RESET"
}

next_version() {
	local major minor patch
	IFS=. read -r major minor patch <<< "$1"
	case "$2" in
		none) echo "$1" ;;
		patch) echo "$major.$minor.$((patch + 1))" ;;
		minor) echo "$major.$((minor + 1)).0" ;;
	esac
}

release_tags() {
	awk -v image="$new_image_version" '{ print "v" $3 "-v" image }' "$WORK_DIR/lines.txt"
}

release_notes() {
	local skipped release notes
	skipped="$(printf '%s\n' "$releases" "$1" "$2" | sort -Vu | awk -v from="$1" -v to="$2" '$0 == to { done = 1 } on && !done; $0 == from { on = NF }')"
	if [ -z "$skipped" ]; then
		echo "its [release notes]($(notes_url "$2"))"
		return
	fi
	notes="the release notes of "
	for release in $skipped; do
		notes+="[v$release]($(notes_url "$release")), "
	done
	echo "${notes%, } and [v$2]($(notes_url "$2"))"
}

support_end() {
	jq -r --arg branch "$1" '.release_branches[] | select(.rel_branch == $branch) | .eol_date' "$WORK_DIR/releases.json"
}

notes_url() {
	jq -r --arg version "$1" '[.release_branches[].releases[]? | select(.version == $version) | .notes // empty] | first // ""
		| "https://alpinelinux.org/" + if . == "" then "releases/" else (rtrimstr(".md") | ascii_downcase) + "/" end' "$WORK_DIR/releases.json"
}

package_versions() {
	awk -F : '/^P:/ { name = substr($0, 3) } /^V:/ { print name, substr($0, 3) }'
}

fetch() {
	curl --proto '=https' --tlsv1.2 -sSf --retry 3 -o "$1" "$2" || die "could not download $2"
}

main
