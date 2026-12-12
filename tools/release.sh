#!/usr/bin/env bash
# Cut a tester release: bump the .toc version, tag, push, then zip here and publish the GitHub
# Release that WowUp picks up as an update. BOLT=1 hands the zip and upload to the release
# workflow on the self-hosted runner (.github/workflows/release.yml) instead, if this PC's uplink is slow.
# Usage: tools/release.sh 0.3.2 ["release notes"]
set -euo pipefail

VERSION="${1:?usage: tools/release.sh <version> [notes]}"
NOTES="${2:-}"
REPO="frznfngrs/SanctuaryUI"
GH_USER="frznfngrs"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOC="$ROOT/SanctuaryUI/SanctuaryUI.toc"
ZIP="$ROOT/dist/SanctuaryUI-$VERSION.zip"
cd "$ROOT"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "Working tree is dirty; commit first." >&2; exit 1
fi
if git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null; then
  echo "Tag v$VERSION already exists." >&2; exit 1
fi

# Syntax-check addon Lua (skip bundled libs).
find SanctuaryUI -name '*.lua' -not -path '*/libs/*' -print0 | xargs -0 -n1 luac5.1 -p
# No accidental globals: a global written by addon code taints Blizzard code that reads it.
tools/check_globals.sh

sed -i "s/^## Version: .*/## Version: $VERSION/" "$TOC"

git add "$TOC"
git commit -m "Release $VERSION"
# An annotated tag: its message is the release notes the workflow publishes.
git tag -a "v$VERSION" -m "${NOTES:-Tester build $VERSION}"

if [[ "${BOLT:-}" != "1" ]]; then
  # Zip here and upload from this PC.
  mkdir -p dist
  # SanctuaryUI and its gear data addons (SanctuaryUI_GearData*), side by side in the zip
  git archive --format=zip -9 -o "$ZIP" HEAD -- SanctuaryUI $(git ls-tree --name-only HEAD | grep '^SanctuaryUI_GearData') ':(exclude)SanctuaryUI/**/.*'
  git push origin HEAD "v$VERSION"
  GH_TOKEN="$(gh auth token -u "$GH_USER")" gh release create "v$VERSION" "$ZIP" \
    -R "$REPO" --title "SanctuaryUI $VERSION" --notes "${NOTES:-Tester build $VERSION}"
  echo "Released v$VERSION -> https://github.com/$REPO/releases/tag/v$VERSION"
  exit 0
fi

# BOLT=1: start .github/workflows/release.yml on the self-hosted runner for the tag; it zips the tag and
# publishes the release. Follow it to the end.
git push origin HEAD "v$VERSION"
export GH_TOKEN="$(gh auth token -u "$GH_USER")"
STARTED="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
gh workflow run release.yml -R "$REPO" --ref main -f tag="v$VERSION"
RUN=""
for _ in $(seq 1 30); do
  RUN="$(gh run list -R "$REPO" --workflow release.yml --event workflow_dispatch --limit 5 \
    --json databaseId,createdAt -q "[.[] | select(.createdAt >= \"$STARTED\")][0].databaseId" 2>/dev/null || true)"
  [[ -n "$RUN" && "$RUN" != "null" ]] && break
  RUN=""
  sleep 2
done
if [[ -z "$RUN" ]]; then
  echo "The release workflow didn't start; see https://github.com/$REPO/actions" >&2; exit 1
fi
gh run watch "$RUN" -R "$REPO" --exit-status --interval 5
echo "Released v$VERSION -> https://github.com/$REPO/releases/tag/v$VERSION"
