#!/bin/sh
# Puts the disk image made by app/package.sh on GitHub, as a release of the repository,
# so a website can link to it. Run it only when the release is wanted: it publishes.
#
#   app/publish.sh            a draft release, seen only by the owners until published on GitHub
#   app/publish.sh --public   a public release, downloadable by anyone at once
#
# The disk image is sent under a name that never changes, PTL-Muninn.dmg, so this link always
# gives the newest public version (for the Download button of a website):
#   https://github.com/<owner>/<repository>/releases/latest/download/PTL-Muninn.dmg
#
# It refuses a disk image that is not notarized, files that are not committed, a commit that
# is not on GitHub, a version that already has a release, and, for --public, a private
# repository. MUNINN_RELEASE_REPO=owner/name sends it to another repository than origin's;
# MUNINN_NOTES=file gives the text of the release instead of the short one written here.
set -eu
cd "$(dirname "$0")"

PUBLIC=0
case "${1:-}" in
    --public) PUBLIC=1 ;;
    "") ;;
    *) echo "Usage: app/publish.sh [--public]" >&2; exit 2 ;;
esac

fail() { printf '!! %s\n' "$*" >&2; exit 1; }

VERSION=$(sed -n 's/^__version__ = "\(.*\)"/\1/p' ../engine/muninn/__init__.py)
TAG="v$VERSION"
DMG="build/dist/PTL-Muninn-$VERSION.dmg"
APP="build/dist/PTL Muninn.app"

# ---- What is sent must be what people can open ----------------------------------------
[ -f "$DMG" ] || fail "No $DMG. Run app/package.sh first (with the Developer ID certificate)."
xcrun stapler validate -q "$DMG" || fail "$DMG has no notarization ticket."
spctl --assess --type open --context context:primary-signature "$DMG" 2>/dev/null \
    || fail "Gatekeeper would refuse $DMG."
BUILT=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
[ "$BUILT" = "$VERSION" ] || fail "The app in build/dist is version $BUILT, the engine says $VERSION."

# ---- And what is on GitHub -------------------------------------------------------------
gh auth status >/dev/null 2>&1 || fail "gh is not signed in to GitHub (gh auth login)."
REPO="${MUNINN_RELEASE_REPO:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"
[ -z "$(git status --porcelain -- . ../engine/muninn ../profiles)" ] \
    || fail "Some files of the app or the engine are not committed: the release would not match the code."
git fetch --quiet origin
COMMIT=$(git rev-parse HEAD)
git branch -r --contains "$COMMIT" | grep -q . \
    || fail "Commit $(git rev-parse --short HEAD) is not on GitHub yet. Push it first."
if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
    fail "$REPO already has a release $TAG. Raise __version__ in engine/muninn/__init__.py."
fi
VISIBILITY=$(gh repo view "$REPO" --json visibility --jq .visibility)
if [ "$PUBLIC" = 1 ] && [ "$VISIBILITY" != "PUBLIC" ]; then
    fail "$REPO is $VISIBILITY: people could not download from it. Make it public first, or publish a draft."
fi

# ---- The release ---------------------------------------------------------------------
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
cp "$DMG" "$WORK/PTL-Muninn.dmg"
( cd "$WORK" && shasum -a 256 PTL-Muninn.dmg > PTL-Muninn.dmg.sha256 )
SUM=$(cut -d' ' -f1 "$WORK/PTL-Muninn.dmg.sha256")
if [ -n "${MUNINN_NOTES:-}" ]; then
    cp "$MUNINN_NOTES" "$WORK/notes.md"
else
    cat > "$WORK/notes.md" <<NOTES
PTL Muninn $VERSION for macOS 14 or later, on Apple Silicon and Intel Macs.

Download **PTL-Muninn.dmg**, open it, and drag PTL Muninn to Applications. Nothing else
to install: Python and ExifTool are inside the app. Signed and notarized by Apple.

SHA-256 of PTL-Muninn.dmg: \`$SUM\`
NOTES
fi

if [ "$PUBLIC" = 1 ]; then KIND="public release"; DRAFT=""; else KIND="draft release"; DRAFT="--draft"; fi
echo "About to make a $KIND $TAG of $REPO, on commit $(git rev-parse --short HEAD),"
echo "with PTL-Muninn.dmg ($(du -h "$DMG" | cut -f1 | tr -d ' '), SHA-256 $SUM)."
printf 'Type yes to go on: '
read -r answer
[ "$answer" = "yes" ] || fail "Nothing was published."

# shellcheck disable=SC2086
gh release create "$TAG" --repo "$REPO" --target "$COMMIT" $DRAFT \
    --title "PTL Muninn $VERSION" --notes-file "$WORK/notes.md" \
    "$WORK/PTL-Muninn.dmg" "$WORK/PTL-Muninn.dmg.sha256"
echo
if [ "$PUBLIC" = 1 ]; then
    echo "Published. The newest version is always at:"
    echo "  https://github.com/$REPO/releases/latest/download/PTL-Muninn.dmg"
else
    echo "Draft made. Publish it on GitHub when it looks right:"
    echo "  https://github.com/$REPO/releases"
fi
