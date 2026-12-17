#!/bin/sh
# Keep generated files outside the watched plugin directory.
set -eu
umask 077
src="$(dirname "$0")"
cache="$HOME/Library/Caches/local.agent-team"
mkdir -p "$cache"
key() { cat "$@" | LC_ALL=C /usr/bin/shasum -a 256 | /usr/bin/cut -c1-64; }
binary="$cache/team-$(key "$src/Team.swift" "$src/ChatTabs.swift" "$src/Queue.swift" "$src/Bubble.swift" "$src/Atlas.swift" "$src/Renderer.swift" "$src/Columns.swift" "$src/Layout.swift")"
atlas="$cache/studio-$(key "$src/Atlas.swift" "$src/Renderer.swift" "$src/Toys.metal")"
if [ ! -x "$binary" ]; then
  temp=$(/usr/bin/mktemp "$cache/build.XXXXXXXX")
  trap 'rm -f "$temp"' EXIT
  /usr/bin/swiftc -O "$src/Team.swift" "$src/ChatTabs.swift" "$src/Queue.swift" "$src/Bubble.swift" "$src/Atlas.swift" "$src/Renderer.swift" "$src/Columns.swift" "$src/Layout.swift" -o "$temp"
  mv "$temp" "$binary"
fi
mkdir -p "$atlas"
# A separate process releases all GPU resources before the floating windows open.
if [ ! -f "$atlas/ready" ] || [ "$(find "$atlas" -name '*.lzfse' -size +0c | wc -l)" -ne 28 ]; then
  "$binary" --bake "$src/Toys.metal" "$atlas"
  touch "$atlas/ready"
fi
if [ "${1:-}" = --prepare ]; then
  echo "$atlas"
  exit 0
fi
exec "$binary" "$atlas"
