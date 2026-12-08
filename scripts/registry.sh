#!/usr/bin/env bash
set -euo pipefail

manifest_digest() {
    local ref=$1 result
    if result=$(docker buildx imagetools inspect "$ref" --format '{{.Manifest.Digest}}' 2>&1); then
        printf '%s\n' "$result"
    elif [[ "$result" != *"$ref: not found"* && "$result" != *"manifest unknown"* ]]; then
        printf '%s\n' "$result" >&2
        return 2
    fi
}

version_digest=$(manifest_digest "$1")
latest_digest=$(manifest_digest "$2")
if [[ -z "$version_digest" || "$version_digest" != "$latest_digest" ]]; then
    printf 'Registry references are missing or differ (%s and %s)\n' "$1" "$2" >&2
    exit 0
fi
printf '%s\n' "$version_digest"
