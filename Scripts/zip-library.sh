#!/bin/bash

build_zip_library() {
    local output="$1"
    local modules="$2"
    mkdir -p "$output"
    xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macosx13.0 -O -whole-module-optimization \
      -parse-as-library -emit-module -module-name ZIPFoundation \
      -emit-module-path "$output/ZIPFoundation.swiftmodule" -emit-library -static \
      -module-cache-path "$modules" Vendor/ZIPFoundation/Sources/*.swift \
      Vendor/ZIPFoundation/CheckedEntries.swift -o "$output/libZIPFoundation.a"
}
