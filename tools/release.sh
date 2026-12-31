#!/usr/bin/env bash
# Publish a Hardline release that the in-game updater (scripts/app/updater.gd)
# picks up, as a GitHub Release on Updater.REPO.
#
#   tools/release.sh 1.0.1                     build, commit + tag, publish
#   tools/release.sh 1.0.1 --notes "New map"   with release notes
#   tools/release.sh 1.0.1 --draft             publish as a draft (the game ignores drafts)
#   tools/release.sh 1.0.1 --no-publish        only build into builds/release/1.0.1
#   tools/release.sh auto --ci                 what .github/workflows/release.yml runs
#   tools/release.sh auto --ci --plan          only print the version and notes it would use
#
# `auto` takes the next patch version after the latest release (or the version
# in project.godot, if that is newer), and stops without a release when nothing
# the players get has changed since. `--ci` commits nothing: the version is only
# stamped into the build, and the tag goes on the commit that was built. It also
# starts the built macOS game once before publishing, and writes the notes from
# the commit subjects unless --notes says otherwise.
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
CI_MODE=0
PLAN=0
while [[ $# -gt 0 ]]; do
	case "$1" in
		--draft) DRAFT="--draft" ;;
		--no-publish) PUBLISH=0 ;;
		--ci) CI_MODE=1 ;;
		--plan) PLAN=1 ;;
		--notes) NOTES="$2"; shift ;;
		*) echo "unknown option $1" >&2; exit 2 ;;
	esac
	shift
done

USAGE="usage: tools/release.sh <major.minor.patch | auto> [--draft] [--notes text] [--no-publish] [--ci] [--plan]"
[[ "$VERSION" == auto || "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "$USAGE" >&2; exit 2; }

REPO=$(sed -n 's/^const REPO := "\(.*\)"$/\1/p' scripts/app/updater.gd)
RUNTIME=$(sed -n 's/^const RUNTIME := \([0-9][0-9]*\).*$/\1/p' scripts/app/updater.gd)
[[ -n "$REPO" && -n "$RUNTIME" ]] || { echo "could not read REPO/RUNTIME from scripts/app/updater.gd" >&2; exit 1; }

newer() { # newer A B: A > B
	[[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)" == "$1" ]]
}

if [[ "$VERSION" == auto || $CI_MODE == 1 ]]; then
	SHIPPED=(. ':!docs' ':!tests' ':!tools' ':!.github' ':!.agents' ':!*.md' ':!.gitignore') # what reaches the players
	# Not "|| true": without the latest release the next version would be a guess.
	LAST=$(gh release view -R "$REPO" --json tagName -q .tagName) || { echo "could not read the latest release of $REPO" >&2; exit 1; }
	git rev-parse -q --verify "$LAST^{commit}" >/dev/null || { echo "tag $LAST is not in this checkout (git fetch --tags)" >&2; exit 1; }
	# A run can wait for hours in GitHub's queue while a newer release goes out.
	# Code without that release in its history would take players back.
	if ! git merge-base --is-ancestor "$LAST" HEAD; then
		echo "nothing new for players: this commit is older than $LAST or lacks it: no release"
		exit 0
	fi
	if [[ "$VERSION" == auto ]]; then
		if git merge-base --is-ancestor HEAD "$LAST" ||
			git diff --quiet "$LAST" HEAD -- "${SHIPPED[@]}"; then
			echo "nothing new for players since $LAST: no release"
			exit 0
		fi
		IFS=. read -r MAJOR MINOR PATCH <<<"${LAST#v}"
		VERSION=$MAJOR.$MINOR.$((PATCH + 1))
		SET=$(sed -n 's/^config\/version="\(.*\)"$/\1/p' project.godot)
		if newer "$SET" "${LAST#v}"; then VERSION=$SET; fi
	fi
	if [[ -z "$NOTES" ]]; then
		NOTES=$(git log --no-merges --format='- %s' "$LAST..HEAD" -- "${SHIPPED[@]}" | grep -vE '^- Hardline [0-9]+\.[0-9]+\.[0-9]+$' | head -40 || true)
	fi
fi
if [[ $PLAN == 1 ]]; then
	printf 'Hardline %s from %s\n%s\n' "$VERSION" "$(git rev-parse --short HEAD)" "$NOTES"
	exit 0
fi

ENGINE=$("$GODOT" --version | tr -d '\r' | awk -F. '{print $NF}')
NATIVE=$(find addons -type f ! -name '*.import' ! -name '*.uid' -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256 | shasum -a 256 | cut -d' ' -f1)
[[ "$ENGINE" =~ ^[0-9a-f]{7,}$ ]] || { echo "could not read the Godot build hash from '$GODOT --version'" >&2; exit 1; }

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
restore() { [[ $PUBLISH == 1 && $CI_MODE == 0 ]] || sed -i '' "s/^config\/version=\".*\"$/config\/version=\"$OLD_VERSION\"/" project.godot; }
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

if [[ $CI_MODE == 1 ]]; then
	# The macOS build must be signed (ad hoc) and start without script errors.
	SMOKE=$(mktemp -d)
	ditto -xk "$OUT/Hardline-$VERSION-macos.zip" "$SMOKE"
	codesign --verify --deep "$SMOKE/Hardline.app"
	log=$(perl -e 'alarm 120; exec @ARGV' "$SMOKE/Hardline.app/Contents/MacOS/Hardline" --headless --quit-after 300 -- --no-update 2>&1) ||
		{ echo "$log" | tail -30 >&2; echo "the built game did not start" >&2; exit 1; }
	if grep -E "SCRIPT ERROR|Parse Error" <<<"$log" >&2; then echo "the built game starts with script errors" >&2; exit 1; fi
	rm -rf "$SMOKE"
	echo "the built macOS game is signed and starts"
fi

if [[ $PUBLISH == 0 ]]; then
	echo "built into $OUT (not published)"
	exit 0
fi

BODY="${NOTES:-Hardline $VERSION}

New players: download the zip for your system. Everyone else: the game updates itself."
if [[ $CI_MODE == 1 ]]; then
	SHA=$(git rev-parse HEAD)
	NOW=$(gh release view -R "$REPO" --json tagName -q .tagName)
	[[ "$NOW" == "$LAST" ]] || { echo "$NOW came out during this build: not publishing $VERSION" >&2; exit 1; }
	FILES=("$OUT"/Hardline-"$VERSION"-*.zip "$OUT"/Hardline-"$VERSION"-*.pck "$OUT/manifest.json")
	if [[ -n "$DRAFT" ]]; then
		# No tag yet: GitHub makes it if someone publishes the draft.
		gh release create "v$VERSION" -R "$REPO" --draft --target "$SHA" --title "Hardline $VERSION" --notes "$BODY" "${FILES[@]}"
	else
		git push -q origin "$SHA:refs/tags/v$VERSION"
		if ! gh release create "v$VERSION" -R "$REPO" --verify-tag --title "Hardline $VERSION" --notes "$BODY" "${FILES[@]}"; then
			# Leave nothing behind, so that the next run can take this version.
			gh release delete "v$VERSION" -R "$REPO" --yes >/dev/null 2>&1 || true
			git push -q origin ":refs/tags/v$VERSION" || true
			echo "publishing v$VERSION failed" >&2
			exit 1
		fi
	fi
	echo "released v$VERSION ${DRAFT:+as a draft }from $SHA"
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
	--notes "$BODY" \
	"$OUT"/Hardline-"$VERSION"-*.zip "$OUT"/Hardline-"$VERSION"-*.pck "$OUT/manifest.json"
if [[ -n "$REMOTE" ]]; then
	echo "published v$VERSION on $REPO (source pushed to $REMOTE, tag v$VERSION)"
else
	echo "published v$VERSION on $REPO (source commit tagged v$VERSION locally)"
fi
