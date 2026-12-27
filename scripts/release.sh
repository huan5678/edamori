#!/bin/bash
# 打包發版：測試 → 建置 → 拆成兩種晶片 → 簽章 → 公證 → 製作 DMG 與 PKG → 公證。
# 這是 GitHub 下載版（Developer ID）；Mac App Store 版請用 Xcode Archive，不走這支腳本。
# 只在本機產生檔案，不會推送或建立 release；最後會印出發布指令。
#
#   scripts/release.sh
#
# 版本取自 MindBridgeApp/project.yml 的 MARKETING_VERSION，成品在 dist/<版本>/。
#
# 事前準備（只需一次）：
#   brew install xcodegen
#   鑰匙圈裡要有 Developer ID Application（簽 App、DMG）與 Developer ID Installer（簽 PKG）憑證
#   xcrun notarytool store-credentials mindbridge --team-id <Team ID>
#
# 可用環境變數覆寫：SIGN_IDENTITY、INSTALLER_IDENTITY（簽章憑證）、NOTARY_PROFILE（公證憑證名稱）
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
NOTARY_PROFILE=${NOTARY_PROFILE:-mindbridge}
VOLUME=/Volumes/Edamori

die() { echo "錯誤：$*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }

VERSION=$(sed -n 's/^ *MARKETING_VERSION: *"\(.*\)".*/\1/p' "$ROOT/MindBridgeApp/project.yml")
[ -n "$VERSION" ] || die "project.yml 裡找不到 MARKETING_VERSION"
DIST="$ROOT/dist/$VERSION"

step "檢查環境（版本 $VERSION）"
command -v xcodegen >/dev/null || die "需要 xcodegen：brew install xcodegen"
[ -z "$(git -C "$ROOT" status --porcelain)" ] || die "有未提交的修改，請先 commit"
[ ! -e "$DIST" ] || die "$DIST 已存在，請先更新版本號，或自行刪除後重跑"
[ ! -e "$VOLUME" ] || die "$VOLUME 已掛載，請先退出"
SIGN_IDENTITY=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning |
    sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}
[ -n "$SIGN_IDENTITY" ] || die "鑰匙圈裡沒有 Developer ID Application 憑證"
INSTALLER_IDENTITY=${INSTALLER_IDENTITY:-$(security find-identity -v |
    sed -n 's/.*"\(Developer ID Installer: .*\)"/\1/p' | head -1)}
[ -n "$INSTALLER_IDENTITY" ] || die "鑰匙圈裡沒有 Developer ID Installer 憑證"
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null ||
    die "公證憑證 $NOTARY_PROFILE 無法使用，請看檔頭的事前準備"

WORK=$(mktemp -d)
cleanup() {
    [ ! -e "$WORK/mounted" ] || hdiutil detach -quiet "$VOLUME" || true
    rm -rf "$WORK"
}
trap cleanup EXIT

# 送審並等結果；沒通過就印出 Apple 的說明。
notarize() {
    local result id
    result=$(xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait 2>&1) || true
    if grep -q 'status: Accepted' <<<"$result"; then echo "公證通過：$(basename "$1")"; return; fi
    echo "$result" >&2
    id=$(sed -n 's/^ *id: //p' <<<"$result" | head -1)
    [ -z "$id" ] || xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" >&2 || true
    return 1
}

notarize_both() {
    local first second failed=0
    notarize "$1" & first=$!
    notarize "$2" & second=$!
    wait $first || failed=1
    wait $second || failed=1
    [ $failed = 0 ] || die "公證沒有通過"
}

# DMG 視窗的圖示位置。會短暫開啟 Finder 視窗，第一次執行要允許控制 Finder。
arrange_window() {
    osascript >/dev/null <<'A'
with timeout of 60 seconds
    tell application "Finder" to tell disk "Edamori"
        open
        set w to container window
        set current view of w to icon view
        set toolbar visible of w to false
        set statusbar visible of w to false
        set bounds of w to {300, 200, 840, 540}
        set o to icon view options of w
        set arrangement of o to not arranged
        set icon size of o to 112
        set position of item "Edamori.app" of w to {150, 150}
        set position of item "Applications" of w to {390, 150}
        update without registering applications
        delay 2
        close
    end tell
end timeout
A
}

# make_dmg <arch> <輸出檔>
make_dmg() {
    local stage="$WORK/$1/stage"
    mkdir -p "$stage"
    ditto "$WORK/$1/Edamori.app" "$stage/Edamori.app"
    ln -s /Applications "$stage/Applications"
    hdiutil create -quiet -volname Edamori -srcfolder "$stage" -fs HFS+ -format UDRW "$WORK/$1/rw.dmg"
    hdiutil attach -quiet -noautoopen "$WORK/$1/rw.dmg"
    touch "$WORK/mounted"
    arrange_window
    sync
    hdiutil detach -quiet "$VOLUME" || { sleep 3; hdiutil detach -quiet "$VOLUME"; }
    rm "$WORK/mounted"
    hdiutil convert -quiet "$WORK/$1/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$2"
    codesign --timestamp -s "$SIGN_IDENTITY" "$2"
}

# make_pkg <arch> <輸出檔>：裝到「應用程式」，並限制 macOS 版本與晶片。
make_pkg() {
    local dir="$WORK/$1/pkg" min
    mkdir -p "$dir/root"
    ditto "$WORK/$1/Edamori.app" "$dir/root/Edamori.app"
    min=$(plutil -extract LSMinimumSystemVersion raw "$dir/root/Edamori.app/Contents/Info.plist")
    # 不允許重新定位，否則安裝程式可能去更新別處的同名 App，而不是裝進「應用程式」。
    pkgbuild --quiet --analyze --root "$dir/root" "$dir/components.plist"
    plutil -replace 0.BundleIsRelocatable -bool NO "$dir/components.plist"
    pkgbuild --quiet --root "$dir/root" --component-plist "$dir/components.plist" \
        --identifier com.nekonod.edamori --version "$VERSION" --install-location /Applications "$dir/Edamori.pkg"
    plutil -create xml1 "$dir/requirements.plist"
    plutil -insert os -json "[\"$min\"]" "$dir/requirements.plist"
    plutil -insert arch -json "[\"$1\"]" "$dir/requirements.plist"
    productbuild --quiet --synthesize --product "$dir/requirements.plist" --package "$dir/Edamori.pkg" "$dir/distribution.xml"
    sed -i '' 's#<options #<title>Edamori</title><options #' "$dir/distribution.xml"
    productbuild --quiet --distribution "$dir/distribution.xml" --package-path "$dir" \
        --timestamp --sign "$INSTALLER_IDENTITY" "$2"
}

step "執行核心測試"
swift test --package-path "$ROOT/MindBridgeCore" >"$WORK/test.log" 2>&1 ||
    { tail -40 "$WORK/test.log" >&2; die "測試沒有通過"; }
grep 'Executed' "$WORK/test.log" | tail -1 || true

step "建置正式版"
(cd "$ROOT/MindBridgeApp" && xcodegen generate --quiet)
xcodebuild -project "$ROOT/MindBridgeApp/MindBridge.xcodeproj" -scheme MindBridge \
    -configuration Release -derivedDataPath "$WORK/build" -destination 'generic/platform=macOS' \
    ONLY_ACTIVE_ARCH=NO ARCHS="arm64 x86_64" CODE_SIGNING_ALLOWED=NO build >"$WORK/build.log" 2>&1 ||
    { grep -E 'error:' "$WORK/build.log" >&2 || tail -40 "$WORK/build.log" >&2; die "建置失敗"; }
APP="$WORK/build/Build/Products/Release/Edamori.app"

step "拆成兩種晶片並簽章"
for arch in arm64 x86_64; do
    mkdir -p "$WORK/$arch"
    ditto "$APP" "$WORK/$arch/Edamori.app"
    lipo "$APP/Contents/MacOS/Edamori" -thin $arch -output "$WORK/$arch/Edamori.app/Contents/MacOS/Edamori"
    codesign --force --options runtime --timestamp \
        --entitlements "$ROOT/MindBridgeApp/MindBridge/Edamori.entitlements" -s "$SIGN_IDENTITY" "$WORK/$arch/Edamori.app"
    codesign --verify --deep --strict "$WORK/$arch/Edamori.app"
    ditto -c -k --sequesterRsrc --keepParent "$WORK/$arch/Edamori.app" "$WORK/$arch/Edamori-$arch.zip"
done

step "公證 app（通常要幾分鐘）"
notarize_both "$WORK/arm64/Edamori-arm64.zip" "$WORK/x86_64/Edamori-x86_64.zip"
for arch in arm64 x86_64; do xcrun stapler staple -q "$WORK/$arch/Edamori.app"; done

step "製作 DMG 與 PKG"
mkdir -p "$WORK/out"
ARM="Edamori-$VERSION-AppleSilicon-arm64.dmg"
INTEL="Edamori-$VERSION-Intel-x86_64.dmg"
make_dmg arm64 "$WORK/out/$ARM"
make_dmg x86_64 "$WORK/out/$INTEL"
make_pkg arm64 "$WORK/out/${ARM%.dmg}.pkg"
make_pkg x86_64 "$WORK/out/${INTEL%.dmg}.pkg"

step "公證 DMG 與 PKG"
notarize_both "$WORK/out/$ARM" "$WORK/out/$INTEL"
for dmg in "$WORK/out/$ARM" "$WORK/out/$INTEL"; do
    xcrun stapler staple -q "$dmg"
    spctl -a -t open --context context:primary-signature "$dmg" || die "$(basename "$dmg") 沒有通過 Gatekeeper"
done
notarize_both "$WORK/out/${ARM%.dmg}.pkg" "$WORK/out/${INTEL%.dmg}.pkg"
for pkg in "$WORK/out/"*.pkg; do
    xcrun stapler staple -q "$pkg"
    spctl -a -t install "$pkg" || die "$(basename "$pkg") 沒有通過 Gatekeeper"
done

mkdir -p "$ROOT/dist"
mv "$WORK/out" "$DIST"
step "完成：$DIST"
(cd "$DIST" && shasum -a 256 ./*.dmg ./*.pkg)
cat <<E2

確認 DMG 與 PKG 沒問題、寫好說明檔之後，發布指令：
  gh release create v$VERSION dist/$VERSION/*.{dmg,pkg} --target $(git -C "$ROOT" rev-parse HEAD) --title "Edamori $VERSION" --notes-file <說明檔>
E2
