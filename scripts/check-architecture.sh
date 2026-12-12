#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
status=0

forbid() {
    local dir="$1" pattern="$2" reason="$3"
    local hits
    hits=$(grep -rnE "^\s*(@testable\s+)?((public|package|internal|fileprivate|private)\s+)?import\s+(${pattern})\b" "$dir" --include='*.swift' || true)
    if [[ -n "$hits" ]]; then
        echo "✗ ${reason}"
        echo "$hits" | sed 's/^/    /'
        status=1
    fi
}

forbid Sources/TerminalCore "AppKit|SwiftUI|GhosttyVt|TerminalPty|TerminalEngine|TerminalUI" \
    "TerminalCore must only depend on Foundation"
forbid Sources/TerminalEngine "TerminalUI|SwiftUI" "TerminalEngine must not depend on the UI layer"
forbid Sources/TerminalUI "GhosttyVt|TerminalPty" "Only TerminalEngine may import libghostty-vt or the PTY"
forbid Sources/TerminalH "GhosttyVt|TerminalPty" "Only TerminalEngine may import libghostty-vt or the PTY"

leaked=$(grep -rnE "^\s*(public\s+)?import\s+GhosttyVt\b" Sources/TerminalEngine --include='*.swift' || true)
if [[ -n "$leaked" ]]; then
    echo "✗ GhosttyVt must be imported with 'internal import' so its types stay inside TerminalEngine"
    echo "$leaked" | sed 's/^/    /'
    status=1
fi

comments=$(grep -rnE '^\s*(//|/\*)' Sources Tests --include='*.swift' --include='*.c' --include='*.h' || true)
if [[ -n "$comments" ]]; then
    echo "✗ Sources must not contain comments (see .agents/rules/comments.md)"
    echo "$comments" | sed 's/^/    /'
    status=1
fi

if [[ $status -eq 0 ]]; then
    echo "✓ architecture boundaries respected"
fi
exit $status
