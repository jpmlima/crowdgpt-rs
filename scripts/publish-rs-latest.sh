#!/usr/bin/env bash
# Publishes the binaries the release workflow built on the rs-latest prerelease.
#
#   scripts/publish-rs-latest.sh ARTIFACTS_DIR
#
# Needs GH_TOKEN, REPO (owner/name) and SHA (the commit they were built from). Publishes
# nothing unless both binaries are there. The binaries go up before the sums, so a download
# that checks them never sees sums newer than the files.
set -euo pipefail

dir=${1:?usage: publish-rs-latest.sh ARTIFACTS_DIR}
: "${REPO:?}" "${SHA:?}"
tag=rs-latest
assets=(crowdgpt-rs-linux-x86_64 crowdgpt-rs-macos-aarch64)

out=$(mktemp -d)
for name in "${assets[@]}"; do
  file=$(find "$dir" -type f -name "$name" | head -n 1)
  if [ -z "$file" ]; then
    echo "missing $name in $dir, nothing published" >&2
    exit 1
  fi
  size=$(stat -c %s "$file")
  if [ "$size" -lt 1000000 ]; then
    echo "$name is only $size bytes, nothing published" >&2
    exit 1
  fi
  cp "$file" "$out/$name"
done
cp LICENSE "$out/crowdgpt-rs-LICENSE.txt"
(cd "$out" && sha256sum "${assets[@]}" > crowdgpt-rs-SHA256SUMS.txt)

notes="Built by GitHub Actions from https://github.com/$REPO/commit/$SHA, the source of these files (GPL-3.0, see crowdgpt-rs-LICENSE.txt).

crowdgpt-rs-linux-x86_64 is for Linux with an NVIDIA or AMD card (glibc 2.35 or newer) and crowdgpt-rs-macos-aarch64 for Macs with Apple silicon. Check a download against crowdgpt-rs-SHA256SUMS.txt. The CrowdGPT client runs the program when it is on the PATH as crowdgpt-rs or set in CROWDGPT_RS_BIN."

if gh release view "$tag" --repo "$REPO" > /dev/null 2>&1; then
  gh api -X PATCH "repos/$REPO/git/refs/tags/$tag" -f sha="$SHA" -F force=true > /dev/null
  gh release edit "$tag" --repo "$REPO" --prerelease --notes "$notes" > /dev/null
else
  gh release create "$tag" --repo "$REPO" --target "$SHA" --prerelease \
    --title "crowdgpt-rs, latest main" --notes "$notes" > /dev/null
fi
binaries=()
for name in "${assets[@]}"; do binaries+=("$out/$name"); done
gh release upload "$tag" "${binaries[@]}" "$out/crowdgpt-rs-LICENSE.txt" --clobber --repo "$REPO"
gh release upload "$tag" "$out/crowdgpt-rs-SHA256SUMS.txt" --clobber --repo "$REPO"
echo "published $tag at $SHA"
