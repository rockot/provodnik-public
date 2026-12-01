#!/bin/bash

version=${PROVODNIK_VERSION:-$(cat VERSION)}
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'Expected a version in X.Y.Z format, received %s\n' "$version" >&2
    exit 2
fi

output=${1:-build/release-$version}
archive="Provodnik-${version}-macOS-arm64.zip"
