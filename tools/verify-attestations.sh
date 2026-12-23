#!/usr/bin/env bash
# Fork test only: checks every attestation of the release in dist/, then that
# a wrong tag, a wrong commit and a changed file are refused.
set -euo pipefail

image=${1:?image, without a tag}
verify=(gh attestation verify --repo "$GITHUB_REPOSITORY"
    --signer-workflow "$GITHUB_REPOSITORY/.github/workflows/release.yml"
    --deny-self-hosted-runners)
exact=(--source-ref "$GITHUB_REF" --source-digest "$GITHUB_SHA")

refuse() { # <reason> <args...>
    local reason=$1 out
    shift
    if out=$("${verify[@]}" "$@" 2>&1); then
        echo "::error::Accepted $reason"
        exit 1
    fi
    printf 'refused %s:\n%s\n' "$reason" "$out"
}

cat dist/digests.txt
mapfile -t digests < <(cut -d' ' -f1 dist/digests.txt | sort -u)
for digest in "${digests[@]}"; do
    [[ $digest =~ ^[0-9a-f]{64}$ ]] || { echo "::error::Bad digest: $digest"; exit 1; }
    "${verify[@]}" "oci://$image@sha256:$digest" "${exact[@]}"
done

mapfile -t names < <(awk '{ print $2 }' dist/checksums.txt)
for name in "${names[@]}"; do
    file=$(jq -r --arg n "$name" 'first(.[] | select(.name == $n) | .path) // empty' dist/artifacts.json)
    [[ -f $file ]] || file=release-assets/$name
    "${verify[@]}" "$file" "${exact[@]}"
done
echo "Verified ${#digests[@]} images and ${#names[@]} files"
((${#digests[@]} && ${#names[@]}))

ref="oci://$image@sha256:${digests[0]}"
refuse "the wrong tag" "$ref" --source-ref refs/tags/v0.0.0-wrong
refuse "the wrong commit" "$ref" --source-digest 0000000000000000000000000000000000000000
tampered=$(mktemp)
cat "$file" - > "$tampered" <<< changed
refuse "a changed file" "$tampered"
echo "Every attestation verified, and the wrong ones were refused"
