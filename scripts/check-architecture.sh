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

forbid Sources/TerminalCore \
    "AppKit|InterfaceKit|SwiftUI|GhosttyVt|TerminalPty|SystemProbe|DataFormats|TerminalEngine|TerminalPanels|TerminalViewers|TerminalUI" \
    "TerminalCore must only depend on Foundation"
forbid Sources/SystemProbe \
    "AppKit|InterfaceKit|SwiftUI|GhosttyVt|TerminalPty|TerminalCore|DataFormats|TerminalEngine|TerminalPanels|TerminalViewers|TerminalUI" \
    "SystemProbe must only depend on Darwin, Foundation and IOKit"
forbid Sources/DataFormats \
    "AppKit|InterfaceKit|SwiftUI|GhosttyVt|TerminalPty|TerminalCore|SystemProbe|TerminalEngine|TerminalPanels|TerminalViewers|TerminalUI" \
    "DataFormats must only depend on Foundation and Compression"
forbid Sources/InterfaceKit \
    "SwiftUI|WebKit|GhosttyVt|TerminalPty|SystemProbe|DataFormats|TerminalEngine|TerminalPanels|TerminalViewers|TerminalUI" \
    "InterfaceKit must only depend on AppKit and TerminalCore"
forbid Sources/TerminalEngine "TerminalUI|TerminalPanels|TerminalViewers|SwiftUI" \
    "TerminalEngine must not depend on the UI layer"
forbid Sources/TerminalEngine/Session "AppKit|CoreText|InterfaceKit" "TerminalSession must not depend on AppKit"
forbid Sources/TerminalPanels "SwiftUI|WebKit|GhosttyVt|TerminalPty|TerminalEngine|TerminalViewers|TerminalUI" \
    "TerminalPanels must only depend on AppKit, InterfaceKit, TerminalCore and SystemProbe"
forbid Sources/TerminalViewers \
    "SwiftUI|WebKit|GhosttyVt|TerminalPty|SystemProbe|TerminalEngine|TerminalPanels|TerminalUI" \
    "TerminalViewers must only depend on AppKit, PDFKit, InterfaceKit, TerminalCore and DataFormats"
forbid Sources/TerminalUI "WebKit|GhosttyVt|TerminalPty|SwiftUI" "Only TerminalEngine may import libghostty-vt or the PTY"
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

max_lines=500
oversized=$(find Sources -name '*.swift' -exec wc -l {} + | awk -v max="$max_lines" '$2 != "total" && $1 > max')
if [[ -n "$oversized" ]]; then
    echo "✗ Source files must stay under ${max_lines} lines: split them by responsibility"
    echo "$oversized" | sed 's/^/    /'
    status=1
fi

if [[ $status -eq 0 ]]; then
    echo "✓ architecture boundaries respected"
fi
exit $status
