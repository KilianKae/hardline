#!/usr/bin/env bash
# Publish a Hardline release that the in-game updater (scripts/app/updater.gd)
# picks up, as a GitHub Release on Updater.REPO.
#
#   tools/release.sh 1.0.1                     build, commit + tag, publish
#   tools/release.sh 1.0.1 --notes "New map"   with release notes
#   tools/release.sh 1.0.1 --draft             publish as a draft (the game ignores drafts)
#   tools/release.sh 1.0.1 --no-publish        only build into builds/release/1.0.1
#
# Builds, per platform (macOS, Windows, Linux):
#   Hardline-<v>-<platform>.zip   the full game, for new players and new executables
#   Hardline-<v>-<platform>.pck   the game data alone, what the updater downloads
# plus manifest.json: the version, the Godot build hash and Updater.RUNTIME the
# data needs, the add-ons fingerprint and each pack's SHA-256 and size.
#
# Refuses to publish when the version is not newer than the latest release,
# when the working tree has changes, or when addons/ changed since the last
# release but Updater.RUNTIME did not (old executables could not run it).
set -euo pipefail
cd "$(dirname "$0")/.."

GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
VERSION=${1:-}
shift || true
DRAFT=""
PUBLISH=1
NOTES=""
while [[ $# -gt 0 ]]; do
	case "$1" in
		--draft) DRAFT="--draft" ;;
		--no-publish) PUBLISH=0 ;;
		--notes) NOTES="$2"; shift ;;
		*) echo "unknown option $1" >&2; exit 2 ;;
	esac
	shift
done
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: tools/release.sh <major.minor.patch> [--draft] [--notes text] [--no-publish]" >&2; exit 2; }

REPO=$(sed -n 's/^const REPO := "\(.*\)"$/\1/p' scripts/app/updater.gd)
RUNTIME=$(sed -n 's/^const RUNTIME := \([0-9][0-9]*\).*$/\1/p' scripts/app/updater.gd)
ENGINE=$("$GODOT" --version | tr -d '\r' | awk -F. '{print $NF}')
NATIVE=$(find addons -type f ! -name '*.import' ! -name '*.uid' -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256 | shasum -a 256 | cut -d' ' -f1)
[[ -n "$REPO" && -n "$RUNTIME" ]] || { echo "could not read REPO/RUNTIME from scripts/app/updater.gd" >&2; exit 1; }
[[ "$ENGINE" =~ ^[0-9a-f]{7,}$ ]] || { echo "could not read the Godot build hash from '$GODOT --version'" >&2; exit 1; }

newer() { # newer A B: A > B
	[[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)" == "$1" ]]
}

if [[ $PUBLISH == 1 ]]; then
	[[ -z "$(git status --porcelain)" ]] || { echo "commit or stash your changes first" >&2; exit 1; }
	gh auth status >/dev/null 2>&1 || { echo "log in with: gh auth login" >&2; exit 1; }
	gh repo view "$REPO" >/dev/null 2>&1 || { echo "GitHub repository $REPO not found (Updater.REPO)" >&2; exit 1; }
	LATEST=$(gh release view -R "$REPO" --json tagName -q .tagName 2>/dev/null || true)
	LATEST=${LATEST#v}
	if [[ -n "$LATEST" ]] && ! newer "$VERSION" "$LATEST"; then
		echo "$VERSION is not newer than the latest release ($LATEST)" >&2; exit 1
	fi
	PREV=$(mktemp -d)
	if gh release download -R "$REPO" -p manifest.json -D "$PREV" >/dev/null 2>&1; then
		read -r PREV_NATIVE PREV_RUNTIME < <(python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); print(m.get("native",""), m.get("runtime",""))' "$PREV/manifest.json")
		if [[ "$PREV_NATIVE" != "$NATIVE" && "$PREV_RUNTIME" == "$RUNTIME" ]]; then
			echo "addons/ changed since $LATEST: raise RUNTIME in scripts/app/updater.gd (players then download the full build once)" >&2
			exit 1
		fi
	fi
	rm -rf "$PREV"
fi

OUT=builds/release/$VERSION
rm -rf "$OUT"
mkdir -p "$OUT"
OLD_VERSION=$(sed -n 's/^config\/version="\(.*\)"$/\1/p' project.godot)
sed -i '' "s/^config\/version=\".*\"$/config\/version=\"$VERSION\"/" project.godot
restore() { [[ $PUBLISH == 1 ]] || sed -i '' "s/^config\/version=\".*\"$/config\/version=\"$OLD_VERSION\"/" project.godot; }
trap restore EXIT

export_one() { # preset platform kind path
	local log
	if ! log=$("$GODOT" --headless --path . "$3" "$1" "$4" 2>&1) || [[ ! -e "$4" ]]; then
		echo "$log" | tail -20 >&2
		echo "export $1 ($3) failed" >&2
		exit 1
	fi
}

echo "Hardline $VERSION: Godot $ENGINE, runtime $RUNTIME"
for pair in macOS:macos Windows:windows Linux:linux; do
	preset=${pair%%:*}; plat=${pair##*:}
	echo "  $preset"
	export_one "$preset" "$plat" --export-pack "$OUT/Hardline-$VERSION-$plat.pck"
	case "$plat" in
		macos) export_one "$preset" "$plat" --export-release "$OUT/Hardline-$VERSION-$plat.zip" ;;
		windows) mkdir -p "$OUT/$plat/Hardline"; export_one "$preset" "$plat" --export-release "$OUT/$plat/Hardline/Hardline.exe" ;;
		linux) mkdir -p "$OUT/$plat/Hardline"; export_one "$preset" "$plat" --export-release "$OUT/$plat/Hardline/Hardline.x86_64" ;;
	esac
	if [[ "$plat" != macos ]]; then
		(cd "$OUT/$plat" && zip -qr "../Hardline-$VERSION-$plat.zip" Hardline)
		rm -rf "${OUT:?}/$plat"
	fi
done

python3 - "$OUT" "$VERSION" "$ENGINE" "$RUNTIME" "$NATIVE" <<'EOF'
import hashlib, json, os, sys
out, version, engine, runtime, native = sys.argv[1:]
packs = {}
for plat in ("macos", "windows", "linux"):
    name = f"Hardline-{version}-{plat}.pck"
    data = open(os.path.join(out, name), "rb").read()
    packs[plat] = {"file": name, "sha256": hashlib.sha256(data).hexdigest(), "size": len(data)}
manifest = {"version": version, "engine": engine, "runtime": int(runtime), "native": native, "packs": packs,
            "builds": {p: f"Hardline-{version}-{p}.zip" for p in packs}}
json.dump(manifest, open(os.path.join(out, "manifest.json"), "w"), indent=2)
EOF
ls -lh "$OUT"

if [[ $PUBLISH == 0 ]]; then
	echo "built into $OUT (not published)"
	exit 0
fi

git add project.godot
git diff --cached --quiet || git commit -qm "Hardline $VERSION"
git tag "v$VERSION"
# When this checkout pushes to REPO, the release points at the exact source commit.
TARGET=()
REMOTE=$(git remote -v | awk -v r="$REPO" '$2 ~ "github.com[:/]" r "(\\.git)?$" && $3 == "(push)" {print $1; exit}')
if [[ -n "$REMOTE" ]]; then
	git push -q "$REMOTE" HEAD "v$VERSION"
	TARGET=(--verify-tag)
fi
gh release create "v$VERSION" -R "$REPO" ${TARGET[@]+"${TARGET[@]}"} $DRAFT --title "Hardline $VERSION" \
	--notes "${NOTES:-Hardline $VERSION}

New players: download the zip for your system. Everyone else: the game updates itself." \
	"$OUT"/Hardline-"$VERSION"-*.zip "$OUT"/Hardline-"$VERSION"-*.pck "$OUT/manifest.json"
if [[ -n "$REMOTE" ]]; then
	echo "published v$VERSION on $REPO (source pushed to $REMOTE, tag v$VERSION)"
else
	echo "published v$VERSION on $REPO (source commit tagged v$VERSION locally)"
fi
