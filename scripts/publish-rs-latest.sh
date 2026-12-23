#!/usr/bin/env bash
# Publishes one binary the release workflow built on the rs-latest prerelease.
#
#   scripts/publish-rs-latest.sh NAME FILE
#
# Needs GH_TOKEN, REPO (owner/name) and SHA (the commit FILE was built from), and runs in
# a checkout with the history of main, which tells it which of two commits is newer. The
# binary goes up with NAME.sha256 and NAME.commit. Each binary is published on its own, so
# one that waits for a runner doesn't hold back the other. A binary older than the one
# already published is skipped, and the tag only moves forward.
set -euo pipefail

name=${1:?usage: publish-rs-latest.sh NAME FILE}
file=${2:?usage: publish-rs-latest.sh NAME FILE}
: "${REPO:?}" "${SHA:?}"
tag=rs-latest

# True when commit $1 is SHA or an ancestor of it. An unknown commit is newer than this
# checkout, so it counts as newer too.
not_newer() { [ "$1" = "$SHA" ] || git merge-base --is-ancestor "$1" "$SHA" 2> /dev/null; }

if [ ! -f "$file" ]; then
  echo "$file is missing, nothing published" >&2
  exit 1
fi
size=$(stat -c %s "$file")
if [ "$size" -lt 1000000 ]; then
  echo "$name is only $size bytes, nothing published" >&2
  exit 1
fi

out=$(mktemp -d)
cp "$file" "$out/$name"
cp LICENSE "$out/crowdgpt-rs-LICENSE.txt"
(cd "$out" && sha256sum "$name" > "$name.sha256")
echo "$SHA" > "$out/$name.commit"

notes="Built by GitHub Actions from the main branch of https://github.com/$REPO, the source of these files (GPL-3.0, see crowdgpt-rs-LICENSE.txt).

crowdgpt-rs-linux-x86_64 is for Linux with an NVIDIA or AMD card (glibc 2.35 or newer) and crowdgpt-rs-macos-aarch64 for Macs with Apple silicon. Each one is published as soon as its build finishes, so the two can come from different commits. NAME.commit names the commit a binary was built from and NAME.sha256 holds its SHA-256 sum. The tag points at the newest of them.

The CrowdGPT client runs the program when it is on the PATH as crowdgpt-rs or set in CROWDGPT_RS_BIN."

created=0
if ! gh release view "$tag" --repo "$REPO" > /dev/null 2>&1; then
  if gh release create "$tag" --repo "$REPO" --target "$SHA" --prerelease \
    --title "crowdgpt-rs, latest main" --notes "$notes" > /dev/null; then
    created=1
  elif ! gh release view "$tag" --repo "$REPO" > /dev/null 2>&1; then
    # A failed create is fine only when the other binary's job made the release meanwhile.
    echo "could not create $tag, nothing published" >&2
    exit 1
  fi
fi

if [ "$created" = 0 ]; then
  mkdir "$out/old"
  if gh release download "$tag" --repo "$REPO" --pattern "$name.commit" --dir "$out/old" > /dev/null 2>&1; then
    old=$(cat "$out/old/$name.commit")
    if ! not_newer "$old"; then
      echo "$tag already has $name from $old, not older than $SHA, skipped"
      exit 0
    fi
  fi
  current=$(gh api "repos/$REPO/git/ref/tags/$tag" --jq .object.sha)
  if not_newer "$current"; then
    gh api -X PATCH "repos/$REPO/git/refs/tags/$tag" -f sha="$SHA" -F force=true > /dev/null
  fi
  gh release edit "$tag" --repo "$REPO" --prerelease --notes "$notes" > /dev/null
fi

# The binary goes up before its sum, so a download never checks it against a sum newer
# than the file.
gh release upload "$tag" "$out/$name" "$out/crowdgpt-rs-LICENSE.txt" --clobber --repo "$REPO"
gh release upload "$tag" "$out/$name.sha256" "$out/$name.commit" --clobber --repo "$REPO"
echo "published $name from $SHA"
