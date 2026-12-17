#!/usr/bin/env bash
set -Eeuo pipefail
shopt -s nullglob
[[ "$RELEASE" =~ ^bambu-studio-[0-9]+(\.[0-9]+){3}-1$ && "$UPSTREAM_COMMIT" =~ ^[a-f0-9]{40}$ ]]
out="$(realpath "${1:?artifact path required}")"
(cd "$out"; sha256sum --strict -c SHA256SUMS)
grep -Fx "Upstream tag: $UPSTREAM_TAG" "$out/build-info.txt"
grep -Fx "Upstream commit: $UPSTREAM_COMMIT" "$out/build-info.txt"
files=("$out"/bambu-studio_*_amd64.deb); [[ "${#files[@]}" == 1 ]]
git archive --format=tar.gz --output="$out/coplo-packaging-source.tar.gz" HEAD
(cd "$out"; rm SHA256SUMS; sha256sum -- * > SHA256SUMS)
if draft=$(gh release view "$RELEASE" --json isDraft --jq .isDraft); then
    [[ "$draft" == true ]] || exit 0
else
    gh release create "$RELEASE" --target main --draft --title "$RELEASE" \
        --notes "Compiled from the official Bambu Studio source: https://github.com/bambulab/BambuStudio/tree/$UPSTREAM_COMMIT . Built directly on Ubuntu 24.04 amd64. The corresponding source and packaging scripts are attached."
fi
gh release upload "$RELEASE" --clobber "$out/"*
gh api "repos/$GITHUB_REPOSITORY/releases/tags/$RELEASE" | python3 -c 'import hashlib,json,pathlib,sys; assets={a["name"]:a for a in json.load(sys.stdin)["assets"]}; files=list(pathlib.Path(sys.argv[1]).iterdir()); assert all(assets[f.name]["size"]==f.stat().st_size and assets[f.name]["digest"]=="sha256:"+hashlib.file_digest(f.open("rb"),"sha256").hexdigest() for f in files)' "$out"
gh release edit "$RELEASE" --draft=false --latest
