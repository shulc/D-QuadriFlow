#!/usr/bin/env bash
# cmake_configure.sh <PACKAGE_DIR>
# Configure the D-QuadriFlow cmake build, auto-downloading Boost headers if needed.
set -euo pipefail

PACKAGE_DIR="${1:-$(dirname "$(cd "$(dirname "$0")" && pwd)")}"

# Determine Boost include dir
BOOST_INC=$("$PACKAGE_DIR/tools/ensure_boost.sh" "$PACKAGE_DIR" | grep BOOST_INCLUDE_DIR | cut -d= -f2)

cmake \
    -S "$PACKAGE_DIR" \
    -B "$PACKAGE_DIR/build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DBOOST_INCLUDE_DIR="$BOOST_INC"
