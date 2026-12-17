#!/bin/sh

set -euo pipefail

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
ROOT_DIR="$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)"
FIREFOX_DIR="$ROOT_DIR/engine/firefox"

TARGET="aarch64-apple-ios"
DISABLE_JEMALLOC=false
FAST_BUILD="${REYNARD_FAST_BUILD:-1}"
SCCACHE_BIN="${SCCACHE_PATH:-$(command -v sccache)}"

for arg in "$@"; do
	case "$arg" in
		--disable-jemalloc)
			DISABLE_JEMALLOC=true
			;;
	esac
done

cd "$ROOT_DIR"

if [ ! -d "$FIREFOX_DIR" ]; then
	echo "Missing firefox source at $FIREFOX_DIR"
	echo "Add the submodule, then run tools/development/update-gecko.sh."
	exit 1
fi

if [ -f "$FIREFOX_DIR/.mozconfig" ]; then
	mv "$FIREFOX_DIR/.mozconfig" "$FIREFOX_DIR/.mozconfig.bak"
fi

{
	echo "ac_add_options --enable-application=mobile/ios"
	echo "ac_add_options --target=$TARGET"
	echo "ac_add_options --enable-ios-target=13.0"
	# 免费 CI 机器（3 核 / 7G）编不动 -O3 全量：默认降到 -O1 并砍掉无障碍，
	# 编译时间大约砍 35-45%。想要完整性能构建：REYNARD_FAST_BUILD=0
	if [ "$FAST_BUILD" = "1" ]; then
		echo "ac_add_options --enable-optimize=-O1"
		echo "ac_add_options --disable-accessibility"
	else
		echo "ac_add_options --enable-optimize"
	fi
	echo "ac_add_options --enable-release"
	echo "ac_add_options --enable-rust-simd"
	if [ "${REYNARD_DISABLE_LTO:-0}" = "1" ]; then
		echo "ac_add_options --disable-lto"
	else
		echo "ac_add_options --enable-lto"
	fi
	echo "ac_add_options --disable-debug"
	echo "ac_add_options --disable-tests"
	echo "ac_add_options --enable-bootstrap"
	echo "ac_add_options --with-ccache=$SCCACHE_BIN"

	echo "mk_add_options 'export RUSTC_WRAPPER=$SCCACHE_BIN'"
	echo "mk_add_options AUTOCLOBBER=1"

	# CI 上内存小，限并发，避免被 OOM 杀
	if [ -n "${REYNARD_JOBS:-}" ]; then
		echo "mk_add_options MOZ_MAKE_FLAGS=-j$REYNARD_JOBS"
		echo "mk_add_options 'export CARGO_BUILD_JOBS=$REYNARD_JOBS'"
	fi

	if [ "$DISABLE_JEMALLOC" = true ] || [ "$FAST_BUILD" = "1" ]; then
		echo "ac_add_options --disable-jemalloc"
	fi
} > "$FIREFOX_DIR/.mozconfig"

if ! rustup target list | grep -q "^$TARGET (installed)"; then
	rustup target add "$TARGET"
fi

cd "$FIREFOX_DIR"
./mach build

rm "$FIREFOX_DIR/.mozconfig"
if [ -f "$FIREFOX_DIR/.mozconfig.bak" ]; then
	mv "$FIREFOX_DIR/.mozconfig.bak" "$FIREFOX_DIR/.mozconfig"
fi
