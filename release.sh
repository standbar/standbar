#!/bin/zsh
# Publishes a new version of Desk Control: builds, notarizes, tags, creates the GitHub
# release with the DMG, and updates the Homebrew cask.
#
#   ./release.sh 1.1                      release notes from the commits since the last release
#   ./release.sh 1.1 --notes-file n.md    release notes from a file
#   DRY_RUN=1 ./release.sh 1.1            check and build only; publish nothing, undo the version bump
#
# Needs: a Developer ID certificate and the `deskcontrol` notarytool profile in the keychain,
# `gh` signed in, and the tap repo at ../homebrew-tap (override with TAP_DIR=...).
set -euo pipefail
cd "$(dirname "$0")"

REPO="alidoost/desk-control"
CASK_NAME="desk-control"
TAP_DIR="${TAP_DIR:-$PWD/../homebrew-tap}"
CASK="$TAP_DIR/Casks/$CASK_NAME.rb"
PLIST="Resources/Info.plist"
DMG="build/DeskControl.dmg"
DRY_RUN="${DRY_RUN:-}"

fail() { print -u2 "✘ $*"; exit 1; }
step() { print "\n▸ $*"; }

# ── Arguments ───────────────────────────────────────────────────────────────
VERSION="${1:-}"
[[ -n "$VERSION" ]] || fail "Usage: ./release.sh <version> [--notes-file <file>]   e.g. ./release.sh 1.1"
[[ "$VERSION" =~ '^[0-9]+(\.[0-9]+){1,2}$' ]] || fail "Version must look like 1.1 or 1.1.2 (got '$VERSION')"
NOTES_FILE=""
if [[ "${2:-}" == "--notes-file" ]]; then
  NOTES_FILE="${3:-}"
  [[ -f "$NOTES_FILE" ]] || fail "Notes file not found: $NOTES_FILE"
fi
TAG="v$VERSION"

# ── Checks ──────────────────────────────────────────────────────────────────
step "Checking everything is ready"
[[ -z "$(git status --porcelain)" ]] || fail "Uncommitted changes in this repo. Commit or stash them first."
[[ "$(git branch --show-current)" == "main" ]] || fail "Not on the main branch."
git fetch -q origin --tags
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || fail "main isn't in sync with GitHub. Pull or push first."
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && fail "Tag $TAG already exists."

CURRENT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
BUILD_NUM="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
[[ "$(printf '%s\n%s\n' "$CURRENT" "$VERSION" | sort -V | tail -1)" == "$VERSION" && "$CURRENT" != "$VERSION" ]] \
  || fail "New version $VERSION must be higher than the current $CURRENT."

security find-identity -v -p codesigning | grep -q "Developer ID Application" \
  || fail "No Developer ID Application certificate in the keychain."
if [[ -z "$DRY_RUN" ]]; then
  xcrun notarytool history --keychain-profile deskcontrol >/dev/null 2>&1 \
    || fail "Notarization login 'deskcontrol' is missing or no longer valid. Run: xcrun notarytool store-credentials deskcontrol ..."
  gh auth status >/dev/null 2>&1 || fail "GitHub CLI isn't signed in. Run: gh auth login"
  [[ -f "$CASK" ]] || fail "Cask not found at $CASK (set TAP_DIR)."
  [[ -z "$(git -C "$TAP_DIR" status --porcelain)" ]] || fail "Uncommitted changes in the tap repo ($TAP_DIR)."
  git -C "$TAP_DIR" pull -q --ff-only || fail "Couldn't update the tap repo."
fi
print "  $CURRENT (build $BUILD_NUM) → $VERSION (build $((BUILD_NUM + 1)))"

# ── Bump version (undone if anything fails before publishing) ───────────────
step "Setting version $VERSION"
restore_plist() { git checkout -q -- "$PLIST"; }
trap 'print -u2 "\n✘ Stopped. Version change undone; nothing was published."; restore_plist' ERR INT
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $((BUILD_NUM + 1))" "$PLIST"

# ── Build, sign, notarize ───────────────────────────────────────────────────
step "Building, signing and notarizing (notarization can take a few minutes)"
if [[ -n "$DRY_RUN" ]]; then NOTARY_PROFILE="" ./build.sh; else NOTARY_PROFILE=deskcontrol ./build.sh; fi

BUILT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "build/Desk Control.app/Contents/Info.plist")"
[[ "$BUILT" == "$VERSION" ]] || { print -u2 "Built app reports version $BUILT"; false; }
if [[ -z "$DRY_RUN" ]]; then
  spctl -a -t open --context context:primary-signature -v "$DMG" 2>&1 | grep -q "Notarized Developer ID" \
    || { print -u2 "The DMG isn't notarized; not publishing."; false; }
fi
SHA="$(shasum -a 256 "$DMG" | awk '{print $1}')"
print "  $DMG  sha256 $SHA"

if [[ -n "$DRY_RUN" ]]; then
  trap - ERR INT
  restore_plist
  print "\n✔ Dry run OK. Built $VERSION (not notarized); version change undone, nothing published."
  exit 0
fi

# ── Release notes ───────────────────────────────────────────────────────────
NOTES="$(mktemp -t deskcontrol-notes)"
if [[ -n "$NOTES_FILE" ]]; then
  cp "$NOTES_FILE" "$NOTES"
else
  PREV_TAG="$(git describe --tags --abbrev=0 2>/dev/null || true)"
  {
    print "## What's changed"
    git log --no-merges --format='- %s' ${PREV_TAG:+$PREV_TAG..}HEAD | grep -v '^- chore: release' || print "- Maintenance release"
    print "\n**Install:** download \`DeskControl.dmg\` and drag Desk Control to Applications, or:"
    print '```\nbrew install --cask alidoost/tap/desk-control\n```'
    print "**Update with Homebrew:** \`brew upgrade --cask desk-control\`"
  } > "$NOTES"
fi

# ── Publish (past this point, nothing is undone automatically) ──────────────
trap - ERR INT
step "Committing and tagging $TAG"
git add "$PLIST"
git commit -q -m "chore: release $VERSION"
git tag -a "$TAG" -m "Desk Control $VERSION"
git push -q origin main "$TAG"

step "Creating the GitHub release"
gh release create "$TAG" "$DMG" --repo "$REPO" --title "Desk Control $VERSION" --notes-file "$NOTES"
rm -f "$NOTES"

step "Updating the Homebrew cask"
sed -i '' -E "s/^  version \".*\"/  version \"$VERSION\"/; s/^  sha256 \".*\"/  sha256 \"$SHA\"/" "$CASK"
grep -q "version \"$VERSION\"" "$CASK" && grep -q "sha256 \"$SHA\"" "$CASK" || fail "Couldn't update $CASK. Edit it by hand."
git -C "$TAP_DIR" add "Casks/$CASK_NAME.rb"
git -C "$TAP_DIR" commit -q -m "feat: update $CASK_NAME to $VERSION"
git -C "$TAP_DIR" push -q

print "\n✔ Released Desk Control $VERSION"
print "  Release:  https://github.com/$REPO/releases/tag/$TAG"
print "  Homebrew: brew update && brew upgrade --cask $CASK_NAME"
