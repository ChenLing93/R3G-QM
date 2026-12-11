# 基于小米 R3G 的 ImmortalWrt 24.10（6.6 内核）· 带 5G QModem 管理器的自用固件 · bug 未知 蓝色大肥鱼完全自控版本   无测试

![启动界面](./images/logo.png)

本仓库**只放编译配方，不含固件本体**。固件由 GitHub Actions 现场编译并挂到 [Releases](../../releases)。

## 怎么出固件

两种方式，任选其一：

| 方式 | 操作 | 结果 |
| :--- | :--- | :--- |
| 手动 | Actions → `Build ImmortalWrt for Xiaomi R3G` → **Run workflow**（`release_tag` 留空会自动生成 `v24.10-YYYYMMDD-r<运行编号>`） | 编译完自动建 Release |
| 打标签 | `git tag v24.10.1 && git push origin v24.10.1` | 以该标签为名自动建 Release |

跑一次大约 40–80 分钟（首次无缓存），产物：

- `*-squashfs-sysupgrade.bin` —— **刷这个**：已跑 OpenWrt/ImmortalWrt 时升级用，breed / SSH 刷入也用它
- `*-initramfs-kernel.bin` —— 救砖用：不写 flash，跑在内存里，进去再 sysupgrade
- `sha256sums.txt` —— 刷前先对校验和

> R3G 这个 target **不出 factory.bin**（别再找了）。

## 仓库里有什么

| 文件 | 作用 |
| :--- | :--- |
| `.config` | 目标设备（ramips/mt7621 · Xiaomi R3G）+ 需要的内核模块与 LuCI 插件 |
| `diy.sh` | 编译前定制：加 QModem feed、拉 Aurora 主题、改默认 LAN `192.168.10.1` 与主机名 `5G-QModem` |
| `.github/workflows/ImmortalWrt-R3G.yml` | CI 全流程：装依赖 → clone 源码 → diy → feeds → defconfig → 校验 → 编译 → 发布 |

## 内置插件

- 🐱 **MaoFan 猫点饭主题**（`luci-theme-maofan`，首启自动设为默认主题）
- 📊 **MaoFan 仪表盘**（`luci-app-maofan`，家庭网络首页：实时连接、终端列表、流量曲线、静态 IP 记忆）
  - 依赖 `maofan-data`（采集后端）与 `maofan-stun`（NAT 类型探测，C 写的、按架构编译）
- 📶 **QModem**（`luci-app-qmodem-next`，4G/5G 模组管理：状态、锁频、SIM 切换、短信）
- 🔗 **UPnP**
- 💬 **WeChatPush** 微信推送
- ✉️ **SMS Tool JS + Gammu**
- 🔌 **USB 模组驱动**：QMI / MBIM / NCM / RNDIS + `option` / `wwan` 串口

## 改配置的注意事项

1. `.config` 里**只写源码 / feed 里真实存在的包名**——写错了 `make defconfig` 会静默丢掉，编出来的固件少功能却不报错。CI 会对关键包做硬校验，少一个直接失败。
2. QModem 是 **feed**（仓库里有 `luci/` 和 `application/` 多个包），必须走 `src-git` + `feeds install`，不能直接 clone 到 `package/`。加 feed 的动作放在 `diy.sh` 里，因此 CI 的顺序是 **diy.sh → feeds update/install → defconfig**。
3. 改 `diy.sh` 时注意 `set -euo pipefail`：任何一步失败都会让编译直接停下，这是刻意的。

## 清理旧固件

Releases 会一次构建攒一个。清理由**手动触发的 workflow** 负责，不挂在编译流程里自动跑：

**Actions → `Cleanup Old Releases` → Run workflow**

| 输入 | 说明 |
| :--- | :--- |
| `keep` | 保留最近几个 Release（默认 1；最新那个永远保留） |
| `dry_run` | `true` = 只预览（默认），`false` = 真删 |

规则：只动 tag 以 `v` 开头的 Release，连同它的 tag 和附件一起删；手工建的 Release 不碰。删了哪些、释放多少，看那次运行的 Summary。

## 版本号里带编译时间

编译时按北京时间取一个时间戳（`YYYYMMDD-HHMM`），写进 `CONFIG_VERSION_CODE`，最终落到固件的 `/etc/openwrt_release`：

```
DISTRIB_DESCRIPTION='ImmortalWrt 24.10-SNAPSHOT 20261111-0155'
```

LuCI **状态 → 概览** 里的「固件版本」显示的就是这一串，刷完机一眼能看出是哪一次编的。CI 在编译结束后会回读 rootfs 里的这个文件，对不上就直接失败、不发版。

## 关于「加速」：MT7621 没有 NSS 等价物

NSS 是高通 IPQ 系列的网络子系统（独立核心 + 固件里做 NAT/WiFi 卸载），**MT7621 上没有对应硬件**。MediaTek 自家的 HNAT/PPE 硬件 NAT 只在厂商 SDK 里，没合进主线内核，ImmortalWrt 24.10 的 ramips 目录下也搜不到相关补丁。所以本固件：

| 手段 | 状态 |
| :--- | :--- |
| **软件流量分载**（nftables flowtable） | **默认打开**，`diy.sh` 写进 `/etc/uci-defaults/99-r3g-defaults`，首启生效 |
| 硬件流量分载（`flow_offloading_hw`） | **别开**：mt7621 驱动不支持 PPE offload，开了不会更快 |
| SFE / shortcut-fe（turboacc） | 24.10 的 feed 里没有维护版本，不引入 |
| 全锥 NAT / BBR | 与加速无关，需要再单独加包 |
| WiFi 侧（MT7603/MT7612 是 PCIe 网卡） | 没有 offload，5G 吞吐上限就是这颗单核 880MHz 的转发能力 |

## 刷机提醒

> 1. 刷前备份原厂固件与 EEPROM；R3G 建议先有 breed 之类的救砖手段。
> 2. 默认 LAN `192.168.10.1`，主机名 `5G-QModem`，无密码，登录后立即改。
> 3. 首次启动 1–3 分钟，别急着断电。
