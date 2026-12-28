#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
root="$PWD"
lab="$root/experiments/aside"
out="$root/.build/aside"
compiler="$root/.build/blood/bin/blood"
if [ ! -x "$compiler" ]; then
    echo 'Run make setup in the project root first.' >&2
    exit 1
fi
export BLOOD_CACHE_DIR="$root/.build/compiler-cache" BLOOD_PKG_CACHE="$root/.build/package-cache"
export BLOOD_TOOLCHAIN=local BLOOD_TOOLCHAIN_AUTO=0 TMPDIR="$root/.build/tmp"
mkdir -p "$TMPDIR" "$out"
src="$(mktemp -d "$out/source.XXXXXX")"
trap 'rm -rf "$src"' EXIT
git init -q "$src"
cp "$lab"/*.blood "$lab/package.lock" "$src/"
for unit in router stream; do
    sed '1s/namespace raz/namespace aside/' "$root/app/virtual_$unit.blood" > "$src/$unit.blood"
done
cd "$src"
"$compiler" check
"$compiler" lint
"$compiler" test --release
"$compiler" build -o "$out/router"
cd "$out"
python3 "$lab/demo.py"
python3 -B "$lab/challenge.py"
xcrun clang -O2 -Wall -Wextra -Werror -fblocks "$lab/scheduler.c" -o "$out/scheduler"
python3 -B "$lab/replay.py"
