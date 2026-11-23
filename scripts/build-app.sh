#!/bin/zsh
set -euo pipefail
project_dir="${0:A:h:h}"
build_dir="/private/tmp/pastey-release-build"
app_output="${1:-$project_dir/../Pastey Local.app}"
if [[ -d /Applications/Xcode.app/Contents/Developer ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
export CLANG_MODULE_CACHE_PATH=/private/tmp/pastey-clang-cache
export SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/pastey-clang-cache
cd "$project_dir"
swift build -c release --scratch-path "$build_dir" --cache-path /private/tmp/pastey-spm-cache --disable-sandbox
binary_dir="$(swift build -c release --scratch-path "$build_dir" --cache-path /private/tmp/pastey-spm-cache --disable-sandbox --show-bin-path)"
mkdir -p "$app_output/Contents/MacOS" "$app_output/Contents/Resources"
cp "$binary_dir/Pastey" "$app_output/Contents/MacOS/Pastey"
if [[ -d "$binary_dir/Pastey_Pastey.bundle" ]]; then
  ditto "$binary_dir/Pastey_Pastey.bundle" "$app_output/Contents/Resources/Pastey_Pastey.bundle"
fi
cat > "$app_output/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Pastey</string>
<key>CFBundleIdentifier</key><string>com.pastey.local</string>
<key>CFBundleName</key><string>Pastey Local</string>
<key>CFBundleDisplayName</key><string>Pastey Local</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>2.0.0</string>
<key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSHumanReadableCopyright</key><string>Independent local clipboard manager.</string>
</dict></plist>
PLIST
swift -module-cache-path /private/tmp/pastey-clang-cache "$project_dir/scripts/make-icon.swift" /private/tmp/PasteyLocal.iconset
iconutil -c icns /private/tmp/PasteyLocal.iconset -o "$app_output/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$app_output"
print -r -- "$app_output"
