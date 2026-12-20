#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

dest="$PWD/build"
sign_id="${REWAVE_SIGN_ID:-}"
notarize=0
dmg=0
local_ffmpeg=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --sign)
      sign_id="${2:-auto}"
      shift 2
      ;;
    --notarize)
      notarize=1
      [[ -z "$sign_id" ]] && sign_id="auto"
      shift
      ;;
    --dmg)
      dmg=1
      shift
      ;;
    --local-ffmpeg)
      local_ffmpeg=1
      shift
      ;;
    *)
      dest="$1"
      shift
      ;;
  esac
done

mkdir -p "$dest"

# Build or refresh the native macOS 26+ SpeechAnalyzer helper when a macOS 26+ SDK is available.
if [[ -f "$PWD/src/native/transcribe_mac.swift" ]] && command -v swiftc >/dev/null 2>&1; then
  if [[ ! -x "$PWD/src/rewave-transcribe" || "$PWD/src/native/transcribe_mac.swift" -nt "$PWD/src/rewave-transcribe" ]]; then
    sdk_ver="$(xcrun --show-sdk-version 2>/dev/null || echo 0)"
    if [[ "${sdk_ver%%.*}" -ge 26 ]] 2>/dev/null; then
      echo "Compiling src/rewave-transcribe..."
      swiftc -O -parse-as-library -target arm64-apple-macos26.0 \
        "$PWD/src/native/transcribe_mac.swift" -o "$PWD/src/rewave-transcribe"
    fi
  fi
fi

# Build or refresh the native macOS 13+ Vision OCR helper when available.
if [[ -f "$PWD/src/native/ocr_mac.swift" ]] && command -v swiftc >/dev/null 2>&1; then
  if [[ ! -x "$PWD/src/rewave-ocr" || "$PWD/src/native/ocr_mac.swift" -nt "$PWD/src/rewave-ocr" ]]; then
    echo "Compiling src/rewave-ocr..."
    swiftc -O -parse-as-library -target arm64-apple-macos13.0 \
      "$PWD/src/native/ocr_mac.swift" -o "$PWD/src/rewave-ocr"
  fi
fi

# Build or refresh the native macOS 13+ MediaPlayer Now Playing library when available.
if [[ -f "$PWD/src/native/mac_nowplaying.swift" ]] && command -v swiftc >/dev/null 2>&1; then
  if [[ ! -f "$PWD/src/librewave_nowplaying.dylib" || "$PWD/src/native/mac_nowplaying.swift" -nt "$PWD/src/librewave_nowplaying.dylib" ]]; then
    echo "Compiling src/librewave_nowplaying.dylib..."
    swiftc -O -emit-library -parse-as-library -target arm64-apple-macos13.0 \
      -Xlinker -install_name -Xlinker @rpath/librewave_nowplaying.dylib \
      "$PWD/src/native/mac_nowplaying.swift" -o "$PWD/src/librewave_nowplaying.dylib"
  fi
fi

export PYINSTALLER_CONFIG_DIR="$dest/pycache"
pyinstaller --noconfirm --distpath "$dest/dist" --workpath "$dest/cache" Rewave.spec

app="$dest/dist/Rewave.app"
if [[ ! -d "$app" ]]; then
  echo "Expected $app" >&2
  exit 1
fi

# Keep PySide6's bundled @rpath FFmpeg libraries by default so Rewave.app is portable
# across Macs without Homebrew. Pass --local-ffmpeg only for local dev AV1 overrides.
if [[ "$local_ffmpeg" -eq 1 && -f "/opt/homebrew/opt/ffmpeg/lib/libavcodec.61.dylib" ]]; then
  lib=/opt/homebrew/opt/ffmpeg/lib
  plugin="$app/Contents/Frameworks/PySide6/Qt/plugins/multimedia/libffmpegmediaplugin.dylib"
  for file in libavcodec.61.dylib libavformat.61.dylib libavutil.59.dylib libswscale.8.dylib libswresample.5.dylib; do
    install_name_tool -change "@rpath/$file" "$lib/$file" "$plugin"
  done
fi

# Resolve signing identity (Developer ID when requested/available, otherwise ad-hoc).
if [[ "$sign_id" == "auto" ]]; then
  sign_id="$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application:/ {print $2; exit}')"
  if [[ -z "$sign_id" ]]; then
    echo "No Developer ID Application certificate found in keychain." >&2
    exit 1
  fi
fi

sign_with_retry() {
  local attempt=1
  while true; do
    if codesign --force --timestamp --options runtime --entitlements "$ent" --sign "$sign_id" "$@"; then
      return 0
    fi
    if [[ "$attempt" -ge 5 ]]; then
      return 1
    fi
    echo "codesign TSA retry $attempt/5..." >&2
    sleep "$attempt"
    attempt=$((attempt + 1))
  done
}

if [[ -n "$sign_id" && "$sign_id" != "-" ]]; then
  ent="$PWD/entitlements.plist"
  echo "Signing Rewave.app with: $sign_id (Hardened Runtime)"
  # Batch-sign nested non-framework Mach-O binaries inside-out, then .framework bundles, then main exe & app.
  batch=()
  while IFS= read -r item; do
    [[ "$item" == *.framework/* ]] && continue
    [[ "$item" == "$app/Contents/MacOS/Rewave" ]] && continue
    if file -b "$item" | grep -q "Mach-O"; then
      batch+=("$item")
      if [[ "${#batch[@]}" -ge 20 ]]; then
        sign_with_retry "${batch[@]}"
        batch=()
      fi
    fi
  done < <(find "$app/Contents" -type f \( -name "*.dylib" -o -name "*.so" -o -perm +111 \))
  if [[ "${#batch[@]}" -gt 0 ]]; then
    sign_with_retry "${batch[@]}"
  fi
  fw_batch=()
  while IFS= read -r fw; do
    fw_batch+=("$fw")
    if [[ "${#fw_batch[@]}" -ge 15 ]]; then
      sign_with_retry "${fw_batch[@]}"
      fw_batch=()
    fi
  done < <(find "$app/Contents" -type d -name "*.framework")
  if [[ "${#fw_batch[@]}" -gt 0 ]]; then
    sign_with_retry "${fw_batch[@]}"
  fi
  sign_with_retry "$app/Contents/MacOS/Rewave"
  sign_with_retry "$app"
  codesign --verify --deep --strict --verbose=2 "$app"
else
  echo "Ad-hoc signing Rewave.app"
  codesign --force --deep --sign - "$app"
fi

if [[ "$notarize" -eq 1 ]]; then
  profile="${REWAVE_NOTARY_PROFILE:-}"
  if [[ -z "$profile" ]]; then
    echo "Set REWAVE_NOTARY_PROFILE to your xcrun notarytool keychain profile name." >&2
    exit 1
  fi
  zip_path="$dest/Rewave-notarize.zip"
  rm -f "$zip_path"
  echo "Submitting Rewave.app to Apple notarization (profile: $profile)..."
  ditto -c -k --keepParent "$app" "$zip_path"
  xcrun notarytool submit "$zip_path" --keychain-profile "$profile" --wait
  rm -f "$zip_path"
  echo "Stapling notarization ticket..."
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  spctl --assess --type execute --verbose=4 "$app"
fi

sign_dmg_with_retry() {
  local attempt=1
  while true; do
    if codesign --force --timestamp --sign "$sign_id" "$@"; then
      return 0
    fi
    if [[ "$attempt" -ge 5 ]]; then
      return 1
    fi
    echo "codesign DMG TSA retry $attempt/5..." >&2
    sleep "$attempt"
    attempt=$((attempt + 1))
  done
}

# Copy final app into workspace root Rewave.app cleanly
rm -rf "$PWD/Rewave.app"
ditto "$app" "$PWD/Rewave.app"
echo "Installed $PWD/Rewave.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$PWD/Rewave.app" 2>/dev/null || true

if [[ "$dmg" -eq 1 ]]; then
  dmg_path="$PWD/Rewave.dmg"
  dmg_tmp="$dest/Rewave-tmp.dmg"
  stage="$dest/dmg-stage"
  cleanup_dmg() {
    rm -rf "$stage" "$dmg_tmp"
  }
  trap cleanup_dmg EXIT
  rm -rf "$stage" "$dmg_tmp" "$dmg_path"
  mkdir -p "$stage"
  ditto "$PWD/Rewave.app" "$stage/Rewave.app"
  ln -s /Applications "$stage/Applications"
  echo "Creating $dmg_path..."
  hdiutil create \
    -volname "Rewave" \
    -srcfolder "$stage" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "$dmg_tmp"
  mv -f "$dmg_tmp" "$dmg_path"
  rm -rf "$stage"

  if [[ -n "$sign_id" && "$sign_id" != "-" ]]; then
    echo "Signing Rewave.dmg with: $sign_id"
    sign_dmg_with_retry "$dmg_path"
    codesign --verify --verbose=2 "$dmg_path"
  fi

  if [[ "$notarize" -eq 1 ]]; then
    profile="${REWAVE_NOTARY_PROFILE:-}"
    if [[ -z "$profile" ]]; then
      echo "Set REWAVE_NOTARY_PROFILE to your xcrun notarytool keychain profile name." >&2
      exit 1
    fi
    echo "Submitting Rewave.dmg to Apple notarization (profile: $profile)..."
    xcrun notarytool submit "$dmg_path" --keychain-profile "$profile" --wait
    echo "Stapling notarization ticket to Rewave.dmg..."
    xcrun stapler staple "$dmg_path"
    xcrun stapler validate "$dmg_path"
    spctl --assess --type open --context context:primary-signature --verbose=4 "$dmg_path"
  fi
  echo "Built $dmg_path"
fi
