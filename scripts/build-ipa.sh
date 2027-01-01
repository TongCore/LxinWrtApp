#!/bin/sh
set -ex
cd "$(dirname "$0")/.."
python3 scripts/make-icon.py
xcodegen generate
xcodebuild -project LxinWrtApp.xcodeproj -list
xcodebuild -project LxinWrtApp.xcodeproj -target LxinWrtApp -configuration Release -destination "generic/platform=iOS" -derivedDataPath build/derived CODE_SIGNING_ALLOWED=NO build
rm -rf build/Payload build/LxinWrtApp.ipa
mkdir build/Payload
cp -R build/derived/Build/Products/Release-iphoneos/LxinWrtApp.app build/Payload/
(cd build && zip -qry LxinWrtApp.ipa Payload && rm -r Payload)
echo "build/LxinWrtApp.ipa"
