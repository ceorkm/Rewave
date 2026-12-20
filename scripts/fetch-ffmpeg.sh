#!/bin/bash
# Download official static Apple Silicon (arm64) FFmpeg & FFprobe release binaries
# into src/bin/ for self-contained, zero-install macOS Rewave.app / Rewave.dmg builds.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "$(uname -s)" != "Darwin" || "$(uname -m)" != "arm64" ]]; then
  echo "This helper downloads macOS Apple Silicon (arm64) static builds." >&2
  echo "On other platforms, install ffmpeg and ffprobe via your package manager." >&2
  exit 1
fi

mkdir -p src/bin
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

for tool in ffmpeg ffprobe; do
  url="https://ffmpeg.martin-riedl.de/redirect/latest/macos/arm64/release/${tool}.zip"
  echo "Downloading ${tool} from ${url}..."
  curl -fL --retry 3 -o "$tmp/${tool}.zip" "$url"
  unzip -qo "$tmp/${tool}.zip" -d "$tmp/${tool}"
  bin="$(find "$tmp/${tool}" -type f -name "$tool" | head -n 1)"
  if [[ -z "$bin" ]]; then
    echo "Could not locate ${tool} inside downloaded archive." >&2
    exit 1
  fi
  install -m 755 "$bin" "src/bin/${tool}"
  bad="$(otool -L "src/bin/${tool}" | grep -E "/opt/homebrew|/usr/local|/Users/" || true)"
  if [[ -n "$bad" ]]; then
    echo "Unexpected non-system dynamic links in src/bin/${tool}:" >&2
    echo "$bad" >&2
    exit 1
  fi
  echo "Installed src/bin/${tool} ($("src/bin/${tool}" -version | head -n 1))"
done
