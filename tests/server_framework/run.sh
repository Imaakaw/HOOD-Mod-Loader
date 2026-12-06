#!/usr/bin/env bash
# Run the real dedicated server scripts in a small Godot project with game API stubs.
set -eu
root_dir="$(cd "$(dirname "$0")/../.." && pwd)"
godot_bin="${GODOT_BIN:-godot}"
test_dir="$(mktemp -d)"
trap 'rm -rf "$test_dir"' EXIT
cp "$root_dir"/tests/server_framework/*.gd "$root_dir"/tests/server_framework/project.godot "$test_dir/"
mkdir -p "$test_dir/hood_modloader"
cp "$root_dir/hood_modloader/server_mode.gd" "$root_dir/hood_modloader/server_framework.gd" "$root_dir/hood_modloader/net_sync.gd" "$test_dir/hood_modloader/"
cp "$root_dir"/hood_modloader/{server_launch,server_web_admin,sandbox_launch,server_favorites,server_downloads,server_instances,server_browser,server_directory,core_patches,script_patcher,gdc_source,mod_loader,classic_mods,voice_chat}.gd "$test_dir/hood_modloader/"
mkdir -p "$test_dir/hood_modloader/api"
cp "$root_dir"/hood_modloader/{scene_inspector,preload_assets}.gd "$test_dir/hood_modloader/"
cp "$root_dir"/hood_modloader/api/{ui,mod_window}.gd "$test_dir/hood_modloader/api/"
cp "$root_dir"/hood_modloader/server_directory.cfg "$test_dir/hood_modloader/"
mkdir -p "$test_dir/hood_modloader/compat/gml" "$test_dir/hood_modloader/security"
mkdir -p "$test_dir/hood_modloader/splash"
cp "$root_dir"/hood_modloader/splash/{assets.gd,splash.gd,splash.json} "$test_dir/hood_modloader/splash/"
cp "$root_dir"/hood_modloader/compat/{universal,overlay}.gd "$test_dir/hood_modloader/compat/"
cp "$root_dir"/hood_modloader/compat/gml/{bridge,gml}.gd "$test_dir/hood_modloader/compat/gml/"
cp "$root_dir/hood_modloader/security/mod_guard.gd" "$test_dir/hood_modloader/security/"
cp "$root_dir/hood server/hood_server.example.cfg" "$test_dir/"
"$godot_bin" --headless --path "$test_dir" --editor --quit > "$test_dir/import.log" 2>&1 || { cat "$test_dir/import.log"; exit 1; }
if grep -E 'SCRIPT ERROR|ERROR:' "$test_dir/import.log"; then exit 1; fi
"$godot_bin" --headless --path "$test_dir" --script res://test.gd --quit-after 600 > "$test_dir/test.log" 2>&1 || { cat "$test_dir/test.log"; exit 1; }
cat "$test_dir/test.log"
if grep -E 'SCRIPT ERROR|ERROR:' "$test_dir/test.log"; then exit 1; fi
grep -q '^PASS: session signals, peer tracking, snapshots, disconnects and configuration$' "$test_dir/test.log"

"$godot_bin" --headless --path "$test_dir" --script res://dependency_test.gd --quit-after 600 -- --no-mods > "$test_dir/dependencies.log" 2>&1 || { cat "$test_dir/dependencies.log"; exit 1; }
cat "$test_dir/dependencies.log"
if grep -E 'SCRIPT ERROR|ERROR:' "$test_dir/dependencies.log"; then exit 1; fi
grep -q '^PASS: dependency ordering and failure propagation$' "$test_dir/dependencies.log"

mkdir -p "$test_dir/scenes/npc" "$test_dir/scenes/vehicles"
printf '[gd_scene format=3]\n\n[node name="Fixture" type="Node3D"]\n' > "$test_dir/scenes/npc/a.tscn"
cp "$test_dir/scenes/npc/a.tscn" "$test_dir/scenes/vehicles/b.tscn"
XDG_DATA_HOME="$test_dir/startup-data" "$godot_bin" --headless --path "$test_dir" --script res://startup_test.gd --quit-after 1200 -- --no-mods --profile-mods > "$test_dir/startup.log" 2>&1 || { cat "$test_dir/startup.log"; exit 1; }
cat "$test_dir/startup.log"
if grep -E 'SCRIPT ERROR|ERROR:' "$test_dir/startup.log"; then exit 1; fi
grep -q '\[profile_fixture\] startup profile: late mod startup' "$test_dir/startup.log"
grep -q '^PASS: splash opt-in, startup profiling and sequential resource warmup$' "$test_dir/startup.log"

"$godot_bin" --headless --path "$test_dir" --script res://guard_test.gd --quit-after 600 > "$test_dir/guard.log" 2>&1 || { cat "$test_dir/guard.log"; exit 1; }
cat "$test_dir/guard.log"
if grep -E 'SCRIPT ERROR|ERROR:|Unicode parsing error' "$test_dir/guard.log"; then exit 1; fi
grep -q '^PASS: guard scans binary and malformed text without UTF-8 errors$' "$test_dir/guard.log"
python3 "$root_dir/tests/server_framework/convert_mod_utf8_test.py" "$(command -v "$godot_bin")"

XDG_DATA_HOME="$test_dir/cleanup-data" "$godot_bin" --headless --path "$test_dir" --script res://classic_cleanup_test.gd --quit-after 600 > "$test_dir/cleanup.log" 2>&1 || { cat "$test_dir/cleanup.log"; exit 1; }
cat "$test_dir/cleanup.log"
if grep -E 'SCRIPT ERROR|ERROR:' "$test_dir/cleanup.log"; then exit 1; fi
grep -q '^PASS: classic removal preserves pre-existing and modified files, retries failed cleanup$' "$test_dir/cleanup.log"

XDG_DATA_HOME="$test_dir/unpacked-data" "$godot_bin" --headless --path "$test_dir" --script res://unpacked_cleanup_test.gd --quit-after 600 > "$test_dir/unpacked.log" 2>&1 || { cat "$test_dir/unpacked.log"; exit 1; }
cat "$test_dir/unpacked.log"
if grep -E 'SCRIPT ERROR|ERROR:' "$test_dir/unpacked.log"; then exit 1; fi
grep -q '^PASS: missing unpacked directory and stale mod cleanup$' "$test_dir/unpacked.log"

"$godot_bin" --headless --path "$test_dir" --script res://scene_inspector_test.gd --quit-after 1800 > "$test_dir/inspector.log" 2>&1 || { cat "$test_dir/inspector.log"; exit 1; }
cat "$test_dir/inspector.log"
if grep -E 'SCRIPT ERROR|ERROR:' "$test_dir/inspector.log"; then exit 1; fi
grep -q '^PASS: scene inspector search, selection, limits and cancellation$' "$test_dir/inspector.log"

python3 "$root_dir/tests/server_framework/splash_assets_test.py" "$(command -v "$godot_bin")" "$test_dir"
XDG_DATA_HOME="$test_dir/splash-lifecycle-data" "$godot_bin" --headless --path "$test_dir" --script res://splash_lifecycle_test.gd --quit-after 1800 > "$test_dir/splash-lifecycle.log" 2>&1 || { cat "$test_dir/splash-lifecycle.log"; exit 1; }
cat "$test_dir/splash-lifecycle.log"
if grep -E 'SCRIPT ERROR|ERROR:' "$test_dir/splash-lifecycle.log"; then exit 1; fi
grep -q '^PASS: splash failure and skip resume the intro$' "$test_dir/splash-lifecycle.log"
if [ "${HOOD_SPLASH_LIVE:-0}" = 1 ]; then
	XDG_DATA_HOME="$test_dir/splash-live-data" "$godot_bin" --headless --path "$test_dir" --script res://splash_live_test.gd --quit-after 1800 > "$test_dir/splash-live.log" 2>&1 || { cat "$test_dir/splash-live.log"; exit 1; }
	cat "$test_dir/splash-live.log"
	if grep -E 'SCRIPT ERROR|ERROR:' "$test_dir/splash-live.log"; then exit 1; fi
	grep -q '^PASS: real URL splash image and audio loaded; skip resumes intro$' "$test_dir/splash-live.log"
fi

"$godot_bin" --headless --path "$test_dir" --script res://network_test.gd --quit-after 1800 > "$test_dir/network.log" 2>&1 || { cat "$test_dir/network.log"; exit 1; }
cat "$test_dir/network.log"
if grep -E 'SCRIPT ERROR|ERROR:' "$test_dir/network.log"; then exit 1; fi
grep -q '^PASS: ENet peer ready, dedicated marker RPC and disconnect$' "$test_dir/network.log"

"$godot_bin" --headless --path "$test_dir" --script res://sync_test.gd --quit-after 1800 > "$test_dir/sync.log" 2>&1 || { cat "$test_dir/sync.log"; exit 1; }
cat "$test_dir/sync.log"
if grep -E 'SCRIPT ERROR|ERROR:' "$test_dir/sync.log"; then exit 1; fi
grep -q '^PASS: ENet handshake, mod messages, late shared state, payload limits and session cleanup$' "$test_dir/sync.log"

python3 "$root_dir/tests/server_framework/user_data_isolation_test.py" "$(command -v "$godot_bin")"
python3 "$root_dir/tests/server_framework/directory_test.py" "$root_dir" "$test_dir" "$(command -v "$godot_bin")"

python3 "$root_dir/tests/server_framework/web_admin_test.py" "$root_dir" "$test_dir" "$godot_bin"
