#!/bin/zsh
# Builds MenuHover, installs it in /Applications and starts it.
# "./build.sh zip" builds build/MenuHover.zip for GitHub releases, signed with Developer ID and notarized if available.
# Needs macOS 27 and Xcode or the Command Line Tools with the macOS 27 SDK.
set -e
cd "${0:A:h}"
APP=build/MenuHover.app
rm -rf build && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp Info.plist $APP/Contents/
cp -R AppIcon.icns en.lproj sl.lproj $APP/Contents/Resources/
swiftc -Osize -swift-version 5 -target arm64-apple-macosx27.0 main.swift BarController.swift IconHider.swift -o $APP/Contents/MacOS/MenuHover
if [[ $1 == zip ]]; then
  DEV_ID=$(security find-identity -v -p codesigning | awk '/Developer ID Application/{print $2; exit}')
  if [[ -n $DEV_ID ]]; then
    PROFILE=${NOTARY_PROFILE:-MenuHover-notary}
    codesign --force --options runtime --timestamp --sign "$DEV_ID" $APP
    codesign --verify --deep --strict --verbose=2 $APP
    ditto -c -k --norsrc --noextattr --keepParent $APP build/MenuHover.zip
    if [[ ${NOTARY_SKIP:-0} != 1 ]]; then
      xcrun notarytool submit build/MenuHover.zip --keychain-profile "$PROFILE" --wait
      xcrun stapler staple $APP
      xcrun stapler validate $APP
      rm -f build/MenuHover.zip
      ditto -c -k --norsrc --noextattr --keepParent $APP build/MenuHover.zip
      spctl -a -vv -t exec $APP
    fi
  else
    echo "warning: no Developer ID Application certificate found; signing ad hoc (not notarized)" >&2
    codesign --force --options runtime --sign - $APP
    ditto -c -k --norsrc --noextattr --keepParent $APP build/MenuHover.zip
  fi
  exit
fi
# Without a certificate the app is signed ad hoc, and macOS forgets its permissions after every rebuild.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID Application/{print $2; exit}')
codesign --force --options runtime --sign "${ID:--}" $APP
pkill -x MenuHover && sleep 1 || true
rm -rf /Applications/MenuHover.app
ditto $APP /Applications/MenuHover.app
open /Applications/MenuHover.app
