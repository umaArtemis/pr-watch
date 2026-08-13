#!/bin/zsh
set -e
cd "$(dirname "$0")"

mkdir -p .build/harness
swiftc -O \
    Sources/PRWatch/Models.swift \
    Sources/PRWatch/GitHubClient.swift \
    Tests/main.swift \
    -o .build/harness/tests

.build/harness/tests
