#!/usr/bin/env bash
# Installs Handle's build tools in the home folder. No sudo. Safe to run twice.
# The first time, read https://developer.android.com/studio/terms and, if you
# agree to it, run: ACCEPT_ANDROID_LICENCE=yes ./setup.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
. ./env.sh

FLUTTER=3.50.4
IMAGE=system-images/android-37.0/google_apis/x86_64
PACKAGES=(platform-tools@37.0.3 emulator@37.3.10 platforms/android-36@2
  build-tools/36.0.0@36.0.0 ndk/28.2.13676358@28.2.13676358 "$IMAGE@8")
AVD=handle
REPO=https://dl.google.com/android/repository

[ "$(uname -m)" = x86_64 ] || { echo "x86_64 only" >&2; exit 1; }
for c in git curl unzip tar sha1sum sha256sum; do
  command -v "$c" >/dev/null || { echo "Missing: $c" >&2; exit 1; }
done

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

# Each install runs in its own subshell and folder, so they can run side by side.
fetch() { # url, sha1|sha256, checksum
  tmp=$(mktemp -d -p "$tmp")
  curl -fL --retry 3 --no-progress-meter -o "$tmp/pkg" "$1"
  echo "$3  $tmp/pkg" | "$2sum" -c --quiet -
  mkdir "$tmp/out"
}
has_rev() { grep -qsE "^Pkg.Revision ?= ?$2\$" "$1/source.properties"; }
wait_all() { local p; for p in "$@"; do wait "$p" || { echo "An install failed, see above." >&2; exit 1; }; done; }
place() { mkdir -p "$(dirname "$2")"; rm -rf "$2"; mv "$1" "$2"; }

install_jdk() {
  if [ ! -x "$JAVA_HOME/bin/javac" ]; then
    echo "== JDK 21.0.13.1+2"
    fetch 'https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/OpenJDK21U-jdk_x64_linux_hotspot_21.0.13.1_2.tar.gz' \
      sha256 bb8a93f9ae6e7a693b2b721e85dbeff26ae1a77447985a8d7afcdd9c7cf6222e
    tar xzf "$tmp/pkg" -C "$tmp/out"; place "$tmp"/out/jdk-* "$JAVA_HOME"
  fi
}
install_fvm() {
  if [ "$("$HOME/fvm/bin/fvm" --version 2>/dev/null || true)" != 4.4.1 ]; then
    echo "== FVM 4.4.1"
    fetch https://github.com/btwld/fvm/releases/download/4.4.1/fvm-4.4.1-linux-x64.tar.gz \
      sha256 a68a058d859378fbf94a0a84032f170ce67f87f35937eaf860f9a463f1f38a2e
    tar xzf "$tmp/pkg" -C "$tmp/out"; place "$tmp/out/fvm" "$HOME/fvm/bin"
  fi
}
install_cmdline_tools() {
  if ! has_rev "$ANDROID_HOME/cmdline-tools/24.0" 24.0; then
    echo "== Android command-line tools 24.0"
    fetch "$REPO/commandlinetools-linux-17093898_latest.zip" sha1 004febf4fc1c08a429c3a8bb9811ce5b48c69652
    unzip -q "$tmp/pkg" -d "$tmp/out"; place "$tmp/out/cmdline-tools" "$ANDROID_HOME/cmdline-tools/24.0"
  fi
}
install_jdk & p1=$!
install_fvm & p2=$!
install_cmdline_tools & p3=$!
wait_all $p1 $p2 $p3

echo "== Flutter $FLUTTER"
fvm install "$FLUTTER" --setup

echo "== Android packages"
missing=()
installed=$(android --no-metrics --sdk="$ANDROID_HOME" sdk list </dev/null)
for p in "${PACKAGES[@]}"; do
  grep -qE "^ *${p%@*} +${p#*@}(\.0)* " <<<"$installed" || missing+=("$p")
done
if [ ${#missing[@]} -gt 0 ]; then
  if [ "${ACCEPT_ANDROID_LICENCE:-}" != yes ]; then
    echo "Still to install: ${missing[*]}"
    echo "Read https://developer.android.com/studio/terms. If you agree to it, run:"
    echo "  ACCEPT_ANDROID_LICENCE=yes ./setup.sh"
    exit 2
  fi
  android --no-metrics --sdk="$ANDROID_HOME" sdk install --force "${missing[@]}" </dev/null
fi

if ! avdmanager list avd -c | grep -qx "$AVD"; then
  echo "== Emulator phone '$AVD'"
  echo no | avdmanager create avd -n "$AVD" -k "${IMAGE//\//;}" -d pixel_7
fi

# The default renderer crashes the emulator on some newer AMD processors.
sed -i 's/^hw.gpu.enabled=.*/hw.gpu.enabled=yes/; s/^hw.gpu.mode=.*/hw.gpu.mode=swiftshader/' \
  "${ANDROID_AVD_HOME:-$HOME/.android/avd}/$AVD.avd/config.ini"

echo "Done. Run '. ./env.sh' in each new terminal before building."
