#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
# Lyrics must never activate or relaunch the player, including on a skipped track.
if grep -En '(reconnect|restore|mainWindow|launch)\(Desktop\.music' Sources/*.swift | grep -v '打开网易云音乐'; then
    echo "Unexpected music window activation" >&2
    exit 1
fi
grep -q 'guard id==Desktop.grok,!active.contains(id)' Sources/Background.swift
echo "PASS  no automatic music launch or window restore"
./swift-build.sh Sources/Clipboard.swift Sources/Converter.swift Tools/Tests.swift -o .build/tests
.build/tests
./swift-build.sh -D DEMO Sources/*.swift Tools/Demo.swift -o .build/preview
.build/preview --panel-test
./swift-build.sh Sources/Live.swift Sources/Background.swift Sources/Lyrics.swift Sources/MusicTimeline.swift Tools/LiveTests.swift -o .build/live-tests
.build/live-tests
./swift-build.sh Sources/Live.swift Sources/Background.swift Sources/Reply.swift Tools/ReplyTests.swift -o .build/reply-tests
.build/reply-tests
