#!/usr/bin/env bash
# packages/core/ergopti-core/tests/common/integration/run-bindings.sh

# ==============================================================================
# MODULE: Shared core bindings runner
# DESCRIPTION:
# Builds the shared core for every target this Linux host can build, then
# replays sum_vectors.json through each system's adapter and prints its
# figures: the measurements of the shared-core plan.
#
# FEATURES & RATIONALE:
# 1. Fails fast: a missing toolchain or a failing vector stops the run, so a
#    figure is never printed for a binding that did not pass.
# 2. Builds outside the checkout (OUT), so nothing untracked is left behind.
#
# USAGE: bash run.sh [--with-wine] [--with-android]
#   OUT=<folder> (default: a new temporary folder), NDK=<android-ndk folder>,
#   LUAJ=<luaj-jse-3.0.1.jar> to add the option (b) measure under LuaJ.
#   --with-wine needs the cloud host's pinned AutoHotkey (install-cloud-host.sh)
#   and a user that is not root.
# ==============================================================================

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# The package root, three folders up: tests/common/integration.
CORE="$(cd "$HERE/../../.." && pwd -P)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
# Every repository path comes from the paths manifest, by its id.
path_of() { (cd "$ROOT" && node -p "require('#paths').abs(...process.argv.slice(1))" "$@"); }
SHARED_LUA="$(path_of 'ergoptia.shared')"
CALC_LUA="$(path_of 'hotstrings' src common template calc.lua)"
ANDROID="$(path_of 'ergoptia.android')"
LUA_BENCH="$(path_of 'tools' prototypes shared-core lua_everywhere_bench.lua)"
WINE_HOST="$(path_of 'tools.test' lib wine-host.cjs)"
JSON_AHK="$(path_of 'ergoptia.windows' core text engine json.ahk)"
VECTORS="$CORE/tests/common/unit/sum_vectors.json"
OUT="${OUT:-$(mktemp -d)}"
WITH_WINE=0
WITH_ANDROID=0
for argument in "$@"; do
	case "$argument" in
		--with-wine) WITH_WINE=1 ;;
		--with-android) WITH_ANDROID=1 ;;
		*) echo "unknown argument: $argument" >&2; exit 2 ;;
	esac
done

export CARGO_TARGET_DIR="$OUT/target"
build() {
	local target="$1"
	shift
	(cd "$CORE" && cargo build --quiet --release --target "$target" "$@")
}
size_of() { stat -c %s "$1"; }

echo "== core"
build x86_64-unknown-linux-gnu
LINUX_LIB="$CARGO_TARGET_DIR/x86_64-unknown-linux-gnu/release"
echo "linux .so: $(size_of "$LINUX_LIB/libergopti_core.so") bytes"

echo "== Linux: LuaJIT FFI"
luajit "$HERE/bindings/luajit_ffi.lua" "$LINUX_LIB/libergopti_core.so" "$VECTORS" "$SHARED_LUA" "$CORE/src/linux"

echo "== macOS path: Lua 5.4 C module (built for Linux here)"
mkdir -p "$OUT/lua"
cc -O2 -shared -fPIC -I/usr/include/lua5.4 "$CORE/src/macos/index.c" \
	"$LINUX_LIB/libergopti_core.a" -o "$OUT/lua/ergopti_core.so" -Wl,--gc-sections -s
lua5.4 "$HERE/bindings/lua_module_vectors.lua" "$OUT/lua" "$VECTORS" "$SHARED_LUA"

echo "== Android path: JNI on the host JVM, against Sum.java"
(cd "$CORE" && cargo build --quiet --release --features jni)
mkdir -p "$OUT/jni/classes"
cp "$CARGO_TARGET_DIR/release/libergopti_core.so" "$OUT/jni/libergopti_jni.so"
# Sum.java reads the names of the functions in the class the Android build writes from the shared data.
node -e 'console.log(require(process.argv[1]).sharedClass())' "$ANDROID/tools/make-data.cjs" >"$OUT/jni/Shared.java"
javac -d "$OUT/jni/classes" "$HERE"/bindings/jni/keyboard/*.java \
	"$ANDROID"/src/keyboard/Sum*.java "$OUT/jni/Shared.java"
java -Djava.library.path="$OUT/jni" -cp "$OUT/jni/classes" keyboard.ReplayVectors "$VECTORS"

if [ "$WITH_ANDROID" = 1 ]; then
	echo "== Android: the APK libraries (NDK, API 26)"
	: "${NDK:?NDK names the android-ndk folder}"
	CLANG="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
	export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$CLANG/aarch64-linux-android26-clang"
	export CARGO_TARGET_X86_64_LINUX_ANDROID_LINKER="$CLANG/x86_64-linux-android26-clang"
	export CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER="$CLANG/armv7a-linux-androideabi26-clang"
	for target in aarch64-linux-android x86_64-linux-android armv7-linux-androideabi; do
		build "$target" --features jni
		echo "$target: $(size_of "$CARGO_TARGET_DIR/$target/release/libergopti_core.so") bytes"
	done
fi

echo "== Site: WebAssembly in Node"
build wasm32-unknown-unknown
WASM="$CARGO_TARGET_DIR/wasm32-unknown-unknown/release/ergopti_core.wasm"
echo "wasm: $(size_of "$WASM") bytes, $(gzip -9c "$WASM" | wc -c) gzipped"
node "$HERE/bindings/wasm.mjs" "$WASM" "$VECTORS"

echo "== Windows: DLL (mingw)"
build x86_64-pc-windows-gnu
DLL="$CARGO_TARGET_DIR/x86_64-pc-windows-gnu/release/ergopti_core.dll"
echo "dll: $(size_of "$DLL") bytes"
if [ "$WITH_WINE" = 1 ]; then
	node "$HERE/bindings/ahk_wine.cjs" "$HERE/bindings/ahk_dllcall.ahk" "$DLL" "$VECTORS" "$OUT/ahk_report.txt" "$WINE_HOST" "$JSON_AHK"
	cat "$OUT/ahk_report.txt"
fi

if [ -n "${LUAJ:-}" ]; then
	echo "== Option (b): calc.lua under LuaJIT, Lua 5.4 and LuaJ"
	luajit "$LUA_BENCH" "$CALC_LUA"
	lua5.4 "$LUA_BENCH" "$CALC_LUA"
	java -cp "$LUAJ" lua "$LUA_BENCH" "$CALC_LUA"
fi
echo "== every binding passed; builds in $OUT"
