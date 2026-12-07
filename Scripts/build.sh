#!/bin/bash
# Compiles each module with swiftc, in dependency order, and assembles the apps in Build/:
#   Breakthrough 2.app            the proving ground
#   breakthrough-2-workshop.app   the vehicle design workshop
# Package.swift describes the same modules for editors and newer toolchains. SwiftPM 5.8 cannot load
# manifests when only the Command Line Tools are installed, so this script does not depend on it.
set -eu
cd "$(dirname "$0")/.."
out="Build/Intermediates"
mkdir -p "$out/Modules" "$out/Libraries" "$out/ModuleCache"
flags=(-O -wmo -target "$(uname -m)-apple-macos13.0" -module-cache-path "$out/ModuleCache" -I "$out/Modules")

sources() { find "Sources/$1" -name '*.swift' | sort; }

library() {
    local files=(); while IFS= read -r f; do files+=("$f"); done < <(sources "$1")
    xcrun swiftc "${flags[@]}" -parse-as-library -module-name "$1" \
        -emit-module -emit-module-path "$out/Modules/$1.swiftmodule" \
        -emit-library -static -o "$out/Libraries/lib$1.a" "${files[@]}"
}

# app MODULE EXECUTABLE "BUNDLE NAME" PLIST
app() {
    local files=(); while IFS= read -r f; do files+=("$f"); done < <(sources "$1")
    xcrun swiftc "${flags[@]}" -module-name "$1" -L "$out/Libraries" \
        "${libs[@]}" "${files[@]}" -o "$out/$2"
    local bundle="Build/$3.app"
    rm -rf "$bundle"
    mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources/Materials"
    cp "$out/$2" "$bundle/Contents/MacOS/$2"
    # The renderers compile this shader source on the Mac's Metal device at launch.
    cp Sources/BTRender/Shaders/*.metal "$bundle/Contents/Resources/"
    cp Sources/BTRender/Materials/*.rgba "$bundle/Contents/Resources/Materials/"
    cp "$4" "$bundle/Contents/Info.plist"
    codesign --force --sign - "$bundle"
}

libs=()
for m in BTCore BTSim BTDesign BTScene BTRender BTShell; do
    if [ -d "Sources/$m" ]; then library "$m"; libs+=("-l$m"); fi
done
app Breakthrough2 Breakthrough2 "Breakthrough 2" Info.plist
if [ -d Sources/Workshop ]; then
    app Workshop breakthrough-2-workshop breakthrough-2-workshop Workshop-Info.plist
fi
