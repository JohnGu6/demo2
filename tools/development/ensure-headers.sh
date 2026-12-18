#!/bin/sh
# 保证 dist/include 里"App 一定要的那几个引擎头"在。
#
# 为什么需要这一步：引擎整编完 dist/include 里应该由 EXPORTS 落好这些头，
# 但 dist 要在 Actions 缓存里来回搬一趟，实测会丢文件（1.0 那条线上
# dist/include/ErrorList.h 每轮必丢）。少一个头的表现是 App 编到一半死在
#   'GeckoView/GeckoViewSwiftSupport.h' file not found
# 白等一轮。所以：编完就地补齐、打成小包给 App job，App job 也不信任缓存。
#
# 补齐顺序：
#   1) 有完整源码树（刚编完的那一轮）  -> 直接从源码树拷（已打过补丁的版本）
#   2) 没有源码树（缓存命中的那一轮）  -> 稀疏克隆 widget/uikit + toolkit/xre，
#      把仓库里那三个"改头"的补丁打上，再拷
# 只拷文件、不改内容，mach 导出的本来就是这些文件本身。

set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
ROOT_DIR="$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)"
DIST="${DIST:-$ROOT_DIR/engine/firefox/obj-aarch64-apple-ios/dist}"
INC="$DIST/include"

# 导出后的相对路径 | 源码树里的相对路径
# GeckoView/ 下面是桥接头真正 include 的三个；mozilla/widget/ 下面是
# browser 里那些 .mm 要的。少一个 xcodebuild 都会报 file not found。
PAIRS='
GeckoView/GeckoViewSwiftSupport.h|widget/uikit/GeckoViewSwiftSupport.h
GeckoView/GeckoViewRuntimeSupport.h|widget/uikit/GeckoViewRuntimeSupport.h
GeckoView/IOSBootstrap.h|toolkit/xre/IOSBootstrap.h
nsError.h|xpcom/base/nsError.h
mozilla/widget/GeckoViewRuntimeSupport.h|widget/uikit/GeckoViewRuntimeSupport.h
mozilla/widget/GeckoViewSupport.h|widget/uikit/GeckoViewSupport.h
mozilla/widget/IOSView.h|widget/uikit/IOSView.h
mozilla/widget/nsWindow.h|widget/uikit/nsWindow.h
mozilla/widget/EventDispatcher.h|widget/uikit/EventDispatcher.h
mozilla/widget/UIKitCompositorWidget.h|widget/uikit/UIKitCompositorWidget.h
mozilla/widget/BackgroundColor.h|widget/uikit/BackgroundColor.h
'

if [ ! -d "$INC" ]; then
	echo "::error::找不到 $INC"
	exit 1
fi

echo "dist/include 现在 $(find "$INC" -type f | wc -l | tr -d ' ') 个文件"

missing=""
while IFS='|' read -r dest src; do
	[ -n "${dest}" ] || continue
	if [ ! -s "$INC/$dest" ]; then
		missing="$missing $dest"
	fi
done <<EOF
$(printf '%s\n' "$PAIRS" | sed '/^$/d')
EOF

if [ -z "$missing" ]; then
	echo "App 需要的引擎头都在"
	exit 0
fi

echo "缺这些：$missing"

SRC="$ROOT_DIR/engine/firefox"
FRESH=""
if [ ! -s "$SRC/widget/uikit/GeckoViewSwiftSupport.h" ]; then
	TAG="$(tr -d '\000\r' < "$ROOT_DIR/engine/release.txt" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
	echo "没有源码树，稀疏克隆 ${TAG} 的 widget/uikit + toolkit/xre"
	WORK="${RUNNER_TEMP:-/tmp}/reynard-engine-headers"
	rm -rf "$WORK"
	git clone --quiet --filter=blob:none --no-checkout --depth 1 --branch "$TAG" \
		https://github.com/mozilla-firefox/firefox "$WORK"
	git -C "$WORK" sparse-checkout init --cone
	git -C "$WORK" sparse-checkout set widget/uikit toolkit/xre xpcom/base
	git -C "$WORK" checkout --quiet
	# 克隆下来的是没打补丁的原版：有的头是补丁改出来的（GeckoViewRuntimeSupport.h
	# 是新增的，UIKitCompositorWidget.h / BackgroundColor.h 也是），所以把这两个
	# 目录下的补丁全打一遍。个别打不上的只告警，不阻断。
	ok=0
	bad=0
	for patch_file in "$ROOT_DIR"/patches/widget/uikit/*.patch "$ROOT_DIR"/patches/toolkit/xre/*.patch; do
		[ -f "$patch_file" ] || continue
		if git -C "$WORK" apply "$patch_file" 2>/dev/null; then
			ok=$((ok + 1))
		else
			bad=$((bad + 1))
			echo "::warning::补丁没打上：$(basename "$patch_file")"
		fi
	done
	echo "稀疏克隆补丁：打成 ${ok} 个，没打上 ${bad} 个"
	SRC="$WORK"
	FRESH="yes"
fi

copied=0
while IFS='|' read -r dest src; do
	[ -n "${dest}" ] || continue
	if [ -s "$INC/$dest" ]; then
		continue
	fi
	if [ ! -s "$SRC/$src" ]; then
		echo "::error::源码里也没有 $src"
		exit 1
	fi
	mkdir -p "$(dirname "$INC/$dest")"
	cp -f "$SRC/$src" "$INC/$dest"
	[ -s "$INC/$dest" ] || { echo "::error::拷完还是空的：$INC/$dest"; exit 1; }
	echo "补入 $dest  <-  ${src}（$(wc -l < "$INC/$dest" | tr -d ' ') 行）"
	copied=$((copied + 1))
done <<EOF
$(printf '%s\n' "$PAIRS" | sed '/^$/d')
EOF

echo "补入 $copied 个，dist/include 现在 $(find "$INC" -type f | wc -l | tr -d ' ') 个文件"

# 断言：桥接头真正 include 的那两个必须有，其它缺了让语法预演去报
for must in GeckoView/GeckoViewSwiftSupport.h GeckoView/IOSBootstrap.h; do
	[ -s "$INC/$must" ] || { echo "::error::还是缺 $must"; exit 1; }
done
echo "桥接头要的头都在"
if [ -n "$FRESH" ]; then
	echo "这一轮用的是稀疏克隆出来的源码"
fi
exit 0
