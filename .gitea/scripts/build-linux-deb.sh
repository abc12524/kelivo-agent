#!/usr/bin/env bash
# 【Gitea 专用】在 debian:trixie 容器内直接构建 Kelivo Linux 桌面版并打包 .deb / tar.gz。
# 与 .github/scripts/build-linux-debian13.sh 的区别：
#   - Gitea job 本身已用 container: debian:trixie 起容器，本脚本在容器内直接跑，不再 docker run
#   - Flutter 走国内镜像 storage.flutter-io.cn（内网拉 storage.googleapis.com 会断流）
#   - 版本号由调用方通过 VERSION 传入，与 apk 共用同一个 1.1.<run_number>
# 由 .gitea/workflows/kelivo-agent-build.yml 的 deb job 调用，工作目录为仓库根。
set -euo pipefail

: "${VERSION:?VERSION 未设置}"
FLUTTER_VERSION="${FLUTTER_VERSION:-3.44.9}"

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  ca-certificates curl git unzip xz-utils file dpkg-dev \
  clang cmake ninja-build pkg-config build-essential \
  libgtk-3-dev liblzma-dev libglu1-mesa-dev \
  libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev \
  libkeybinder-3.0-dev libayatana-appindicator3-dev libunwind-dev

# Flutter：优先复用 PATH 里已有的（Gitea 工具链步骤已装到 toolcache）；
# 独立 debian:trixie 容器里没有时才从国内镜像下载到 /opt/flutter。
FLUTTER_DIR="/opt/flutter"
if command -v flutter >/dev/null 2>&1; then
  echo "使用已有 Flutter: $(command -v flutter)"
else
  if [ ! -x "${FLUTTER_DIR}/bin/flutter" ]; then
    curl -fL --retry 3 -o /tmp/flutter.tar.xz \
      "https://storage.flutter-io.cn/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz"
    rm -rf "${FLUTTER_DIR}"
    tar -xJf /tmp/flutter.tar.xz -C /opt
    rm -f /tmp/flutter.tar.xz
  fi
  export PATH="${FLUTTER_DIR}/bin:${PATH}"
fi
git config --global --add safe.directory "${FLUTTER_DIR}"
git config --global --add safe.directory "$PWD"

flutter --version
flutter config --enable-linux-desktop
flutter pub get

# cargokit 预编译库：super_native_extensions / irondash 的 rust_builder 构建时会去
# GitHub Releases 下目标平台的 .so，内网这条下载偶发 "Connection closed before full
# header was received"，重试耗尽后整个 Linux 构建直接失败（2026-12-04 run 172/173）。
# 镜像里按 <crate_hash>/<target>_<lib> 预置了产物，这里兜底复制进各插件的 build
# 目录；pub 缓存里的 cargokit 也打了“/opt/cargokit 优先”的补丁（见
# r210:/opt/kelivo-img/patch-cargokit.py），两条路任一命中就不联网。
if [ -d /opt/cargokit ]; then
  for plug in build/linux/x64/release/plugins/*/cargokit_build; do
    [ -d "$plug" ] || continue
    for h in /opt/cargokit/*/; do
      [ -d "$h" ] || continue
      hash=$(basename "$h")
      mkdir -p "${plug}/precompiled/${hash}"
      cp -f "${h}"* "${plug}/precompiled/${hash}/"
    done
    echo "已预置 cargokit 产物: ${plug}"
  done
fi

flutter build linux --release

BUNDLE="build/linux/x64/release/bundle"
[ -d "$BUNDLE" ] || { echo "❌ 缺少构建产物目录: $BUNDLE"; exit 1; }

# 便携 tar.gz
tar -C "$BUNDLE" -czf "Kelivo_linux_${VERSION}_debian13_amd64.tar.gz" .

# 组装 .deb
PKG=/tmp/kelivo-deb
rm -rf "$PKG"
mkdir -p "$PKG/DEBIAN" "$PKG/opt/kelivo" "$PKG/usr/bin" \
  "$PKG/usr/share/applications" \
  "$PKG/usr/share/icons/hicolor/256x256/apps"
cp -a "$BUNDLE"/. "$PKG/opt/kelivo/"
ln -s /opt/kelivo/kelivo "$PKG/usr/bin/kelivo"

ICON_SOURCE="linux/kelivo.png"
[ -f "$ICON_SOURCE" ] || ICON_SOURCE="assets/app_icon.png"
install -m 644 "$ICON_SOURCE" "$PKG/usr/share/icons/hicolor/256x256/apps/kelivo.png"

cat > "$PKG/usr/share/applications/kelivo.desktop" <<'EOF'
[Desktop Entry]
Name=Kelivo
Comment=LLM chat client with agent tools
Exec=/opt/kelivo/kelivo
Path=/opt/kelivo
Icon=kelivo
Terminal=false
Type=Application
Categories=Utility;Network;
StartupWMClass=kelivo
Keywords=LLM;Chat;AI;
EOF

# 运行时依赖：ldd 取 soname，再用 dpkg 通配匹配（与 GitHub 正式版逻辑一致）
mapfile -t SONAMES < <(
  for bin in "$PKG/opt/kelivo/kelivo" "$PKG"/opt/kelivo/lib/*.so*; do
    [ -f "$bin" ] || continue
    ldd "$bin" 2>/dev/null || true
  done | awk '/=>/ {print $1}' | sort -u
)
mapfile -t DEP_PKGS < <(
  for so in "${SONAMES[@]}"; do
    dpkg -S "*/$so" 2>/dev/null || true
  done \
    | cut -d: -f1 \
    | tr ',' '\n' \
    | sed 's/^ *//' \
    | grep -v '^$' \
    | grep -v '^kelivo$' \
    | sort -u
)
DEPENDS=$(IFS=,; echo "${DEP_PKGS[*]}")
DEPENDS="${DEPENDS:-libgtk-3-0t64 | libgtk-3-0, libc6}"

echo "运行时依赖: ${DEPENDS}"

cat > "$PKG/DEBIAN/control" <<EOF
Package: kelivo
Version: ${VERSION}
Section: utils
Priority: optional
Architecture: amd64
Maintainer: Psyche <your@email.com>
Installed-Size: $(du -sk "$PKG/opt" | cut -f1)
Depends: ${DEPENDS}
Recommends: xdg-utils
Description: Kelivo - LLM chat client with agent tools (Gitea test build)
 A Flutter-based LLM chat client with device tools, skills and memory.
EOF

dpkg-deb --build --root-owner-group "$PKG" \
  "Kelivo_linux_${VERSION}_debian13_amd64.deb"

ls -lh "Kelivo_linux_${VERSION}_debian13_amd64."*
