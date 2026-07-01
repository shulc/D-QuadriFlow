#!/usr/bin/env bash
# ensure_boost.sh <PACKAGE_DIR>
# Ensures Boost and Eigen headers are available for the D-QuadriFlow build.
#
# Strategy (in order):
#  1. System headers at /usr/include/boost — use them directly.
#  2. Vendor directory $PACKAGE_DIR/build/vendor already populated — reuse.
#  3. Fedora/RHEL: dnf download + rpm2cpio into the vendor directory.
#  4. Debian/Ubuntu: dpkg-query + apt-get download + dpkg-deb into vendor.
#  5. Fall through with a clear error asking the user to install manually.
#
# On success, prints to stdout:
#   BOOST_INCLUDE_DIR=/path/to/boost_parent
# so the caller can pass it to cmake.

set -euo pipefail

PACKAGE_DIR="${1:-$(dirname "$(cd "$(dirname "$0")" && pwd)")}"
VENDOR_DIR="$PACKAGE_DIR/build/vendor"
BOOST_SYSTEM="/usr/include/boost/graph/adjacency_list.hpp"

# ---- Check system first ----
if [ -f "$BOOST_SYSTEM" ]; then
    echo "BOOST_INCLUDE_DIR=/usr/include"
    exit 0
fi

# ---- Check pre-populated vendor dir ----
if [ -f "$VENDOR_DIR/usr/include/boost/graph/adjacency_list.hpp" ]; then
    echo "BOOST_INCLUDE_DIR=$VENDOR_DIR/usr/include"
    exit 0
fi

# ---- Check macOS Homebrew paths ----
for homebrew_prefix in /opt/homebrew /usr/local; do
    if [ -f "$homebrew_prefix/include/boost/graph/adjacency_list.hpp" ]; then
        echo "BOOST_INCLUDE_DIR=$homebrew_prefix/include"
        exit 0
    fi
done

# ---- Try Fedora/RHEL rpm download (no sudo needed) ----
if command -v dnf &>/dev/null && command -v rpm2cpio &>/dev/null; then
    echo "Downloading boost-devel headers (no install — dnf download + rpm2cpio)..." >&2
    mkdir -p "$VENDOR_DIR"
    TMPDIR_RPM="$(mktemp -d)"
    trap 'rm -rf "$TMPDIR_RPM"' EXIT

    if dnf download boost-devel --destdir="$TMPDIR_RPM" --arch x86_64 2>/dev/null; then
        RPM_FILE="$(ls "$TMPDIR_RPM"/boost-devel-*.x86_64.rpm 2>/dev/null | head -1)"
        if [ -n "$RPM_FILE" ]; then
            (cd "$VENDOR_DIR" && rpm2cpio "$RPM_FILE" | cpio -idmu --quiet 2>/dev/null)
            if [ -f "$VENDOR_DIR/usr/include/boost/graph/adjacency_list.hpp" ]; then
                echo "BOOST_INCLUDE_DIR=$VENDOR_DIR/usr/include"
                exit 0
            fi
        fi
    fi
fi

# ---- Try Debian/Ubuntu apt download ----
if command -v apt-get &>/dev/null && command -v dpkg-deb &>/dev/null; then
    echo "Downloading libboost-dev headers (apt-get download)..." >&2
    mkdir -p "$VENDOR_DIR"
    TMPDIR_DEB="$(mktemp -d)"
    trap 'rm -rf "$TMPDIR_DEB"' EXIT

    if (cd "$TMPDIR_DEB" && apt-get download libboost-dev libboost-graph-dev 2>/dev/null); then
        for deb in "$TMPDIR_DEB"/*.deb; do
            dpkg-deb -x "$deb" "$VENDOR_DIR" 2>/dev/null || true
        done
        if [ -f "$VENDOR_DIR/usr/include/boost/graph/adjacency_list.hpp" ]; then
            echo "BOOST_INCLUDE_DIR=$VENDOR_DIR/usr/include"
            exit 0
        fi
    fi
fi

# ---- Give up ----
cat >&2 <<'EOF'
ERROR: Could not find or auto-download Boost headers.

D-QuadriFlow requires Boost development headers (header-only graph algorithms).
Install them manually:

  Fedora/RHEL:     sudo dnf install boost-devel
  Debian/Ubuntu:   sudo apt install libboost-dev libboost-graph-dev
  macOS (brew):    brew install boost
  macOS (ports):   sudo port install boost

Then re-run: dub build
EOF
exit 1
