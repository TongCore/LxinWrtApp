#!/bin/sh
set -ex
cd "$(dirname "$0")/.."
xcodegen generate
xcodebuild -project LxinWrtApp.xcodeproj -list
xcodebuild -project LxinWrtApp.xcodeproj -scheme LxinWrtApp -configuration Release -destination "generic/platform=iOS" -derivedDataPath build/derived CODE_SIGNING_ALLOWED=NO build
rm -rf build/Payload build/LuCI.ipa
mkdir build/Payload
cp -R build/derived/Build/Products/Release-iphoneos/LuCI.app build/Payload/
(cd build && zip -qry LuCI.ipa Payload && rm -r Payload)
echo "build/LuCI.ipa"
