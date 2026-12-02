#!/bin/sh
# Exits 0 when XCTest is available (full Xcode), 1 otherwise (Command Line Tools only).
dev_dir="$(xcode-select -p 2>/dev/null)" || exit 1
for candidate in \
    "$dev_dir/Platforms/MacOSX.platform/Developer/Library/Frameworks/XCTest.framework" \
    "$dev_dir/Library/Frameworks/XCTest.framework"
do
    [ -d "$candidate" ] && exit 0
done
exit 1
