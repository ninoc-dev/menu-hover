#!/bin/zsh
# Builds MenuHover, installs it in /Applications and starts it.
# "./build.sh zip" only makes build/MenuHover.zip, without a developer signature, for GitHub releases.
# Needs macOS 27 and Xcode or the Command Line Tools with the macOS 27 SDK.
set -e
cd "${0:A:h}"
APP=build/MenuHover.app
rm -rf build && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp Info.plist $APP/Contents/
cp -R AppIcon.icns en.lproj sl.lproj $APP/Contents/Resources/
swiftc -Osize -swift-version 5 -target arm64-apple-macosx27.0 main.swift BarController.swift -o $APP/Contents/MacOS/MenuHover
if [[ $1 == zip ]]; then
  codesign --force --options runtime --sign - $APP
  ditto -c -k --norsrc --noextattr --keepParent $APP build/MenuHover.zip
  exit
fi
# Without a certificate the app is signed ad hoc, and macOS forgets its permissions after every rebuild.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID Application/{print $2; exit}')
codesign --force --options runtime --sign "${ID:--}" $APP
pkill -x MenuHover && sleep 1 || true
rm -rf /Applications/MenuHover.app
ditto $APP /Applications/MenuHover.app
open /Applications/MenuHover.app
