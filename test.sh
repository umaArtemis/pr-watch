#!/bin/zsh
set -e
cd "$(dirname "$0")"

mkdir -p .build/harness
swiftc -O \
    Sources/Vigia/Models.swift \
    Sources/Vigia/GitHubClient.swift \
    Tests/main.swift \
    -o .build/harness/tests

.build/harness/tests
