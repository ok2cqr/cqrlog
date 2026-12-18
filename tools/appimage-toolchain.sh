#!/bin/bash

# Prepares Ubuntu 22.04 for building the Qt5 AppImage.
#
# An AppImage runs only on systems whose glibc is at least as new as the one
# of the build host, so it is built on the oldest supported Ubuntu LTS. What
# that release has too old comes from elsewhere:
#   * Lazarus and its libQt5Pas - built from source (the release the flatpak
#     uses); Ubuntu 22.04 has 2.2.0, and its libQt5Pas misses functions the
#     newer LCL calls
#   * SQLite - built from source; CQRLOG needs 3.44, Ubuntu 22.04 has 3.37
#   * MariaDB server - 10.11 from the MariaDB repository. The AppImage bundles
#     it and older AppImages had 10.11: a database written by it does not open
#     in 10.6 from Ubuntu 22.04, so never go to an older series here
#
# Usage (from the repo root):
#   ./tools/appimage-toolchain.sh
#   make appimage-qt5 \
#     LAZBUILD="/opt/cqrlog-toolchain/lazarus/lazbuild --lazarusdir=/opt/cqrlog-toolchain/lazarus" \
#     LIBSQLITE=/opt/cqrlog-toolchain/lib/libsqlite3.so.0

set -o errexit -o nounset -o pipefail

PREFIX=/opt/cqrlog-toolchain

LAZARUS_URL=https://gitlab.com/freepascal.org/lazarus/lazarus/-/archive/lazarus_4_2/lazarus-lazarus_4_2.tar.gz
LAZARUS_SHA256=3e3b037ffb81a479db54abb94242d7f42fe9dd6d1a431a914336a99e211162a8

SQLITE_DIR=sqlite-amalgamation-3550000
SQLITE_URL=https://www.sqlite.org/2026/$SQLITE_DIR.zip
# sqlite.org publishes SHA3-256 (d1ae05ff...b824214); this is the SHA-256 of
# the same file
SQLITE_SHA256=c3408626159420e3096ff78825648787eb92e3e1250ecbae1ea096cfeb1fd782

MARIADB_SERIES=10.11

. /etc/os-release
if [ "$VERSION_CODENAME" != jammy ] ; then
    echo "ERROR: this script is for Ubuntu 22.04 (jammy), not $PRETTY_NAME"
    exit 1
fi

export DEBIAN_FRONTEND=noninteractive
APT="sudo DEBIAN_FRONTEND=noninteractive apt-get"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fetch() { # url file sha256
    wget -nv -O "$TMP/$2" "$1"
    echo "$3  $TMP/$2" | sha256sum -c -
}

echo "=== Packages"
$APT update
$APT install -y ca-certificates wget
sudo install -d /etc/apt/keyrings
sudo wget -nv -O /etc/apt/keyrings/mariadb.pgp https://mariadb.org/mariadb_release_signing_key.pgp
echo "deb [signed-by=/etc/apt/keyrings/mariadb.pgp] https://deb.mariadb.org/$MARIADB_SERIES/ubuntu jammy main" |
    sudo tee /etc/apt/sources.list.d/mariadb.list > /dev/null
$APT update
$APT install -y --no-install-recommends \
    build-essential git unzip file python3 \
    autoconf automake libtool pkg-config \
    fpc fpc-source libssl-dev \
    qtbase5-dev libqt5x11extras5-dev libqt5svg5-dev qt5-qmake \
    libmysqlclient21 mariadb-server \
    libfuse2

# The bundled server must be the one from the MariaDB repository
mysqld --version
mysqld --version | grep -qF "Ver $MARIADB_SERIES." || {
    echo "ERROR: mysqld is not MariaDB $MARIADB_SERIES"
    exit 1
}

sudo rm -rf "$PREFIX"
sudo install -d -o "$(id -u)" -g "$(id -g)" "$PREFIX" "$PREFIX/lazarus" "$PREFIX/lib"

echo "=== Lazarus"
fetch "$LAZARUS_URL" lazarus.tar.gz "$LAZARUS_SHA256"
tar xzf "$TMP/lazarus.tar.gz" -C "$PREFIX/lazarus" --strip-components 1
make -C "$PREFIX/lazarus" lazbuild

echo "=== libQt5Pas"
(
    cd "$PREFIX/lazarus/lcl/interfaces/qt5/cbindings"
    qmake -qt=5
    make -j4
    # where the linker and linuxdeploy look by themselves
    sudo cp -a libQt5Pas.so* /usr/lib/
    sudo ldconfig
)

echo "=== SQLite"
fetch "$SQLITE_URL" sqlite.zip "$SQLITE_SHA256"
unzip -q "$TMP/sqlite.zip" -d "$TMP"
gcc -O2 -fPIC -shared -DSQLITE_ENABLE_COLUMN_METADATA \
    -Wl,-soname,libsqlite3.so.0 -o "$PREFIX/lib/libsqlite3.so.0" \
    "$TMP/$SQLITE_DIR/sqlite3.c" -lm

echo "=== Done: $("$PREFIX/lazarus/lazbuild" --version), $PREFIX"
