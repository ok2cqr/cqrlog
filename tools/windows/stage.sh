#!/bin/sh
# Lays out a Windows installation of CQRLOG for tools/windows/cqrlog.iss:
#
#   <out>/bin/              cqrlog.exe, sqlite3.dll, OpenSSL 3, hamlib (rigctld, rotctld, ...)
#   <out>/share/cqrlog/     data files, the same set as `make install` on Linux
#   <out>/licenses/         licences of the bundled third-party parts
#   <out>/COPYING.txt       CQRLOG licence, shown by the installer
#   <out>/cqrlog.ico        installer icon
#   <out>/version.txt       version from src/uVersion.pas
#
# cqrlog.exe looks for ..\share\cqrlog and for rigctld.exe/rotctld.exe next to
# itself, so the layout is part of the program, not a choice of the installer.
# TrustedQSL is not bundled: it has to be the user's own installation, which
# holds the certificates; cqrlog.exe finds it in Program Files.
#
# Usage: tools/windows/stage.sh <path to cqrlog.exe> <output dir>
# The downloads are cached in $CQR_WIN_CACHE (default ~/.cache/cqrlog-windows)
# and checked against the SHA-256 sums below.

set -eu

SQLITE_ZIP=sqlite-dll-win-x64-3550000.zip
SQLITE_URL=https://www.sqlite.org/2026/$SQLITE_ZIP
#sqlite.org publishes SHA3-256 (5f7a30b2...3820a14); this is the SHA-256 of
#the same file, so plain sha256sum/shasum can check it
SQLITE_SHA256=7a33322371a02704554eace07eeb93d05f424533bd58ca4208c982d944e5e046

HAMLIB_VER=4.7.2
HAMLIB_ZIP=hamlib-w64-$HAMLIB_VER.zip
HAMLIB_URL=https://github.com/Hamlib/Hamlib/releases/download/$HAMLIB_VER/$HAMLIB_ZIP
#from SHA256SUM-w64-4.7.2 of the release
HAMLIB_SHA256=8553bc6c5c6032e8debf99c017e98f58fed7e07e7c25d04815dc3e8bbe3304c7
#rigctld/rotctld run the rig and the rotator, -l lists the models for
#Preferences; rigctl/rotctl are for the user's own troubleshooting
HAMLIB_FILES="rigctld.exe rotctld.exe rigctl.exe rotctl.exe libhamlib-4.dll
              libusb-1.0.dll libgcc_s_seh-1.dll libwinpthread-1.dll"

#OpenSSL 3.5 LTS for HTTPS (callbooks, LoTW, eQSL, log upload), the FireDaemon
#build: needs only the Windows UCRT, no Visual C++ redistributable.
#SHA-256 as published on https://kb.firedaemon.com/support/solutions/articles/4000121705
OPENSSL_VER=3.5.10
OPENSSL_ZIP=openssl-$OPENSSL_VER.zip
OPENSSL_URL=https://download.firedaemon.com/FireDaemon-OpenSSL/$OPENSSL_ZIP
OPENSSL_SHA256=4526dede16e734b270873920ff5c49b3902bdc00c63dd8fb140e76d225553c98

if [ $# -ne 2 ]; then
  echo "usage: $0 <cqrlog.exe> <output dir>" >&2
  exit 2
fi
EXE=$1
OUT=$2
REPO=$(cd "$(dirname "$0")/../.." && pwd)
CACHE=${CQR_WIN_CACHE:-$HOME/.cache/cqrlog-windows}

[ -f "$EXE" ] || { echo "$EXE not found" >&2; exit 1; }

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

#fetch <url> <file> <sha256>: download once into the cache, always verify
fetch() {
  mkdir -p "$CACHE"
  if [ ! -f "$CACHE/$2" ]; then
    curl -fsSL -o "$CACHE/$2.part" "$1"
    mv "$CACHE/$2.part" "$CACHE/$2"
  fi
  if [ "$(sha256 "$CACHE/$2")" != "$3" ]; then
    echo "$2: SHA-256 mismatch, delete $CACHE/$2 and check the source" >&2
    exit 1
  fi
}

fetch "$SQLITE_URL" "$SQLITE_ZIP" "$SQLITE_SHA256"
fetch "$HAMLIB_URL" "$HAMLIB_ZIP" "$HAMLIB_SHA256"
fetch "$OPENSSL_URL" "$OPENSSL_ZIP" "$OPENSSL_SHA256"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
unzip -q "$CACHE/$SQLITE_ZIP" -d "$TMP/sqlite"
unzip -q "$CACHE/$HAMLIB_ZIP" -d "$TMP/hamlib"
unzip -q "$CACHE/$OPENSSL_ZIP" -d "$TMP/openssl"
HL=$TMP/hamlib/hamlib-w64-$HAMLIB_VER

rm -rf "$OUT"
D=$OUT/share/cqrlog
mkdir -p "$OUT/bin" "$OUT/licenses/hamlib" "$D/help/img" "$D/voice_keyer"

cp "$EXE" "$OUT/bin/cqrlog.exe"
cp "$TMP/sqlite/sqlite3.dll" "$OUT/bin/"
for f in $HAMLIB_FILES; do
  cp "$HL/bin/$f" "$OUT/bin/"
done
cp "$HL/COPYING.txt" "$HL/COPYING.LIB.txt" "$HL/LICENSE.txt" "$HL/README.w64-bin.txt" \
   "$OUT/licenses/hamlib/"
cp "$TMP/openssl/x64/bin/libssl-3-x64.dll" "$TMP/openssl/x64/bin/libcrypto-3-x64.dll" "$OUT/bin/"
cp "$TMP/openssl/LICENSE.txt" "$OUT/licenses/openssl.txt"
printf 'SQLite is in the public domain: https://www.sqlite.org/copyright.html\n' \
   > "$OUT/licenses/sqlite.txt"

cd "$REPO"
cp -R ctyfiles members xplanet zipcodes images "$D/"
cp help/*.* "$D/help/"
cp help/img/* "$D/help/img/"
cp voice_keyer/README voice_keyer/F10.mp3 "$D/voice_keyer/"
cp src/changelog.html "$D/"
cp COPYING "$OUT/COPYING.txt"
cp src/cqrlog.ico "$OUT/cqrlog.ico"

#the same sed as the Makefile: the numeric version only
v() { sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p" src/uVersion.pas; }
printf '%s.%s.%s' "$(v cMAJOR)" "$(v cMINOR)" "$(v cRELEAS)" > "$OUT/version.txt"

#macOS tar/cp leave AppleDouble files behind on some file systems
find "$OUT" -name '._*' -delete

echo "staged CQRLOG $(cat "$OUT/version.txt") in $OUT"
