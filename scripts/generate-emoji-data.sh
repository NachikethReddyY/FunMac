#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

# HTTPS only, including after redirects.
fetch() {
    curl --proto '=https' --proto-redir '=https' --tlsv1.2 -fsSL "$@"
}

fetch https://unicode.org/Public/18.0.0/emoji/emoji-test.txt -o "$tmp/emoji-test.txt"
fetch https://raw.githubusercontent.com/unicode-org/cldr-json/48.0.0/cldr-json/cldr-annotations-full/annotations/en/annotations.json -o "$tmp/annotations.json"
fetch https://raw.githubusercontent.com/unicode-org/cldr-json/48.0.0/cldr-json/cldr-annotations-derived-full/annotationsDerived/en/annotations.json -o "$tmp/annotationsDerived.json"

echo '8f3735cda1f92a779d78af67cf86066bb1f07143dc22f2ac29394d9bc57ab21a  '"$tmp/emoji-test.txt" | shasum -a 256 -c -
echo 'f22083cb86dffb63a643d5bacb5d9899f82d2fa5d388ad4f3aed72184acef505  '"$tmp/annotations.json" | shasum -a 256 -c -
echo '15c9457afa703a32dcc78d54626418a91e820fe0ddd67b7d491c4c4d9f5846ab  '"$tmp/annotationsDerived.json" | shasum -a 256 -c -
cd "$root"
swift scripts/emoji/GenerateEmojiData.swift "$tmp"
