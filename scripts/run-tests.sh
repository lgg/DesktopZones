#!/bin/zsh

set -euo pipefail

script_dir="${0:A:h}"
project_dir="${script_dir:h}"
self_test="$project_dir/.build/desktop-zones-self-test"

mkdir -p "$project_dir/.build"
# Compile all production sources except the application's competing @main entry point.
sources=("$project_dir"/Sources/DesktopZones/**/*.swift(.N))
sources=("${(@)sources:#*/DesktopZonesMain.swift}")
(( ${#sources[@]} > 0 ))
profile_dir=$(mktemp -d "$project_dir/.build/.self-test-profile.XXXXXX")
trap 'rm -rf -- "$profile_dir"' EXIT
swiftc -swift-version 6 -parse-as-library -profile-generate -profile-coverage-mapping \
    "${sources[@]}" "$project_dir/Tests/SelfTest.swift" -o "$self_test"
LLVM_PROFILE_FILE="$profile_dir/self-test.profraw" "$self_test"
xcrun llvm-profdata merge -sparse "$profile_dir/self-test.profraw" -o "$profile_dir/self-test.profdata"
xcrun llvm-cov report "$self_test" -instr-profile="$profile_dir/self-test.profdata" \
    "${sources[@]}"

