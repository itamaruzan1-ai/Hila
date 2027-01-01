#!/bin/bash
# Builds an unsigned IPA (Flare signs it). Used by both GitHub Actions and Codemagic.
# usage: build.sh <build number>
set -eo pipefail
N=${1:-1}
which xcodegen >/dev/null || brew install xcodegen
xcodegen generate
xcodebuild -project Avira.xcodeproj -scheme Avira -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  MARKETING_VERSION=1.$N CURRENT_PROJECT_VERSION=$N build > build.log 2>&1 \
  || { grep -E "error:" build.log | sort -u | head -50; tail -5 build.log; exit 1; }
APP=build/Build/Products/Release-iphoneos/Avira.app
# Embed entitlements with an ad-hoc signature so the signer keeps them
codesign --force --sign - --entitlements Widget/Widget.entitlements "$APP/PlugIns/AviraWidget.appex"
codesign --force --sign - --entitlements App/App.entitlements "$APP"
rm -rf Payload Avira.ipa && mkdir Payload && cp -R "$APP" Payload/
zip -qry Avira.ipa Payload
ls -la Avira.ipa
