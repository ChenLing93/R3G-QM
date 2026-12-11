#!/bin/bash
# ============================================================
# 在 ImmortalWrt 源码树里做本地定制。
# 由 CI 在 `feeds update` 之前调用：这里要做的事会影响 feed 索引，
# 所以顺序是 ① 改默认值 ② 加 feed ③ 放独立包，最后才 feeds update/install。
# 也可以本地跑：把 immortalwrt 源码放在本仓库同级目录，然后 ./diy.sh
# ============================================================
set -euo pipefail

SRC="immortalwrt"

if [ ! -d "$SRC" ]; then
    echo "错误：找不到 $SRC 目录，请先把 ImmortalWrt 源码 clone 到本仓库根目录下" >&2
    exit 1
fi

echo "==> 1/4 修改默认 LAN IP 与主机名"
CFG_GEN="$SRC/package/base-files/files/bin/config_generate"
if [ ! -f "$CFG_GEN" ]; then
    echo "错误：找不到 $CFG_GEN，源码结构可能变了" >&2
    exit 1
fi

# 默认 LAN IP：192.168.1.1 -> 192.168.10.1
if grep -q '192\.168\.1\.1' "$CFG_GEN"; then
    sed -i 's/192\.168\.1\.1/192.168.10.1/g' "$CFG_GEN"
else
    echo "警告：config_generate 里没找到 192.168.1.1，默认 IP 未改动" >&2
fi

# 默认主机名：ImmortalWrt -> 5G-QModem
if grep -q 'ImmortalWrt' "$CFG_GEN"; then
    sed -i 's/ImmortalWrt/5G-QModem/g' "$CFG_GEN"
else
    echo "警告：config_generate 里没找到 ImmortalWrt，默认主机名未改动" >&2
fi

echo "    当前值："
grep -nE "192\.168\.10\.1|5G-QModem" "$CFG_GEN" | head -n 5 | sed 's/^/    /'

echo "==> 2/4 加入 QModem feed"
# QModem 是 feed（含 luci/ 与 application/ 多个包），官方安装方式就是挂 feed，
# 直接 git clone 到 package/ 下不会被正确索引。
if ! grep -qE '^[[:space:]]*src-git[[:space:]]+qmodem[[:space:]]' "$SRC/feeds.conf.default"; then
    echo 'src-git qmodem https://github.com/ChenLing93/QModem.git;main' >> "$SRC/feeds.conf.default"
    echo "    已写入 feeds.conf.default"
else
    echo "    feeds.conf.default 里已有 qmodem，跳过"
fi
grep -n 'qmodem' "$SRC/feeds.conf.default" | sed 's/^/    /'

echo "==> 3/4 拉取 MaoFan 主题 + 仪表盘（独立包，放进 package/）"
# 上游仓库根下是 packages/<四个包>，这里只把包目录搬进源码树的 package/，
# 不整个 clone 进去——避免把仓库里的 docs/tests/.git 一并带进构建。
MAOFAN_REPO="https://github.com/huladabang/luci-theme-maofan.git"
MAOFAN_TMP="$SRC/.maofan-src"
if [ -d "$MAOFAN_TMP/.git" ]; then
    echo "    已有 $MAOFAN_TMP，跳过 clone"
else
    rm -rf "$MAOFAN_TMP"
    git clone --depth=1 "$MAOFAN_REPO" "$MAOFAN_TMP"
fi

for pkg in luci-theme-maofan luci-app-maofan maofan-data maofan-stun; do
    if [ -d "$MAOFAN_TMP/packages/$pkg" ]; then
        rm -rf "$SRC/package/$pkg"
        cp -r "$MAOFAN_TMP/packages/$pkg" "$SRC/package/$pkg"
        echo "    package/$pkg"
    else
        echo "错误：$MAOFAN_TMP/packages/$pkg 不存在（上游目录结构变了？）" >&2
        exit 1
    fi
done

# 主题包里必须带 uci-defaults，否则首启不会切过去，刷完还是 bootstrap
if [ ! -f "$SRC/package/luci-theme-maofan/root/etc/uci-defaults/30-luci-theme-maofan" ]; then
    echo "错误：主题包里没有 uci-defaults/30-luci-theme-maofan，默认主题不会生效" >&2
    exit 1
fi

echo "==> 4/4 首启默认值：主题切到 MaoFan + 打开软件流量分载"
# 主题：上游 luci-theme-maofan 的 uci-defaults 只「注册」主题，注释写着
# 「Activation is explicit, preserving the current choice」——它不替你切过去。
# 不自己指一下 mediaurlbase，刷完还是原来那套（bootstrap/argon），等于白装。
#
# 加速：MT7621 上没有 NSS 那种网络子系统，MediaTek 自家的 HNAT/PPE 硬件卸载也没合进主线内核，
# ImmortalWrt 24.10 的 ramips 里也找不到相关补丁。实际能用的只有 nftables flowtable
# （软件快速路径，firewall4 已依赖 kmod-nft-offload）。
# 硬件那个开关（flow_offloading_hw）不要开：驱动不支持，开了没有任何效果。
DEFAULTS="$SRC/package/base-files/files/etc/uci-defaults/99-r3g-defaults"
mkdir -p "$(dirname "$DEFAULTS")"
cat > "$DEFAULTS" <<'EOF'
#!/bin/sh
# 默认主题：MaoFan
uci -q set luci.themes.Maofan='/luci-static/maofan'
uci -q set luci.main.mediaurlbase='/luci-static/maofan'
uci commit luci

# 软件流量分载（MT7621 只有这个是真的加速，硬件分载别开）
[ -f /etc/config/firewall ] || exit 0
uci -q get firewall.@defaults[0] >/dev/null || exit 0
uci -q set firewall.@defaults[0].flow_offloading='1'
uci commit firewall
exit 0
EOF
command -v chmod >/dev/null 2>&1 && chmod +x "$DEFAULTS"
echo "    已写入 $DEFAULTS"

echo "==> diy.sh 执行完成"
