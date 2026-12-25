#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

if [[ $# -ne 1 ]]; then
    printf 'Usage: %s <version-or-tag>\n' "$0" >&2
    exit 1
fi

version="${1#v}"
version="${version#V}"

if [[ -z "$version" ]]; then
    exit 1
fi

extract_notes() {
    awk -v ver="$2" '
BEGIN {
    target = "## [" ver "]"
    tlen = length(target)
    in_section = 0
}
{
    if (substr($0, 1, 3) == "## ") {
        if (in_section) {
            exit
        }
        if (substr($0, 1, tlen) == target && (length($0) == tlen || substr($0, tlen + 1, 1) ~ /[[:space:]]/)) {
            in_section = 1
            next
        }
    }
    if (in_section) {
        lines[++count] = $0
    }
}
END {
    if (!in_section || count == 0) {
        exit 1
    }
    start = 1
    while (start <= count && lines[start] ~ /^[[:space:]]*$/) {
        start++
    }
    end = count
    while (end >= start && lines[end] ~ /^[[:space:]]*$/) {
        end--
    }
    if (start > end) {
        exit 1
    }
    for (i = start; i <= end; i++) {
        print lines[i]
    }
}
' "$1"
}

english_version="$version"
chinese_version="$version"
if [[ "$version" == Unreleased || "$version" == 未发布 ]]; then
    english_version=Unreleased
    chinese_version=未发布
fi
english="$(extract_notes CHANGELOG.md "$english_version")"
chinese="$(extract_notes CHANGELOG.zh-CN.md "$chinese_version")"
printf '## English\n\n%s\n\n## 简体中文\n\n%s\n' "$english" "$chinese"
