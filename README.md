# Kyocera KC-01 / miraie KYL23 — 设备树

京瓷 2015–2016 年的两台 MSM8926 手机，LineageOS 14.1 的设备树。

| | |
|---|---|
| 机型 | KC-01（KYV36，固件 102.x）、miraie KYL23（201.x） |
| SoC | Qualcomm MSM8926（msm8226 平台，四核 Krait，Adreno 305） |
| 屏幕 | 720×1280 |
| 出厂系统 | Android 4.4.4，内核 Linux 3.4 |
| 目标 | LineageOS 14.1（可用）；17.1（规划中） |

两台机器共用一块板，官方系统通刷。device 层的差异只有 `fstab`、`init.rc` 和几个
product 属性；内核层的差异在侧键、触摸曲线和电池曲线，这些在
[kernel 仓](https://github.com/Skilemon/android_kernel_kyocera_msm8926) 里。

## 四个仓库

| 仓库 | 内容 | 分支 |
|---|---|---|
| **本仓库** | device 树、构建脚本、manifest、文档 | `cm-14.1` |
| [`android_vendor_kyocera_msm8926`](https://github.com/Skilemon/android_vendor_kyocera_msm8926) | 568 条 blob 清单 + makefile（二进制在 Release） | `cm-14.1` |
| [`android_kernel_kyocera_msm8926`](https://github.com/Skilemon/android_kernel_kyocera_msm8926) | 内核改动（3.4 归档 / 4.19 开发） | `kyocera-3.4` |
| [`android_device_kyocera_msm8926-twrp`](https://github.com/Skilemon/android_device_kyocera_msm8926-twrp) | TWRP device 树 | `twrp-7.1` |

拆开的原因是修改节奏不同：blob 清单只在换固件版本时动，内核有独立的版本线，
recovery 已经冻结在 wp6 不动了。放在一个仓库里时，改一个 `mkhybrid.py` 的参数会
出现在设备树的提交历史里。

**本仓库的根就是 AOSP 的 `device/kyocera/`**，所以 `repo sync` 之后不用再拷任何东西。

## 现在能做什么

| 功能 | 状态 |
|---|---|
| 开机、显示、触摸、按键 | ✅ |
| Wi-Fi 2.4/5 GHz | ✅ |
| 音频（扬声器、听筒、耳机、麦克风） | ✅ |
| 蓝牙 | ✅ |
| 通话、短信、移动数据 | ✅ |
| 相机 | ⚠️ 预览可用，拍照与闪光灯不稳 |
| GPS | ⚠️ 见 [DEVICE_NOTES §50](docs/DEVICE_NOTES.md) |
| TWRP | ✅ 见 [TWRP 仓](https://github.com/Skilemon/android_device_kyocera_msm8926-twrp) |

相机和 GPS 的现状与排查记录都在 [`docs/DEVICE_NOTES.md`](docs/DEVICE_NOTES.md)，
那是这个仓库里最长的文件（330 KB），按主题分节。

## 构建

```bash
./scripts/deps.sh          # 一次
./scripts/build.sh both    # 出两个包
```

细节、机器要求、常见错误见 [`docs/BUILD.md`](docs/BUILD.md)。

构建不需要预先配好 manifest，也不需要从别处拉补丁再手工打——`scripts/sync.sh`
把 `manifests/kyocera.xml` 放进 `.repo/local_manifests/`，然后一次 sync 到位。

## 目录

```
（仓库根 = device/kyocera）
├── msm8926-common/       两台共享：平台参数、QCDT、prebuilt、sepolicy
│   ├── BoardConfigCommon.mk
│   ├── msm8926-common.mk
│   ├── prebuilt/         内核、DTB、字体、kc 工具
│   ├── patches/          对 cm-14.1 源码的补丁
│   └── sepolicy/
├── kc01/                 KC-01 专属（5 个文件 + rootdir）
├── kyl23/                KYL23 专属（同上）
├── manifests/            local_manifest
├── scripts/              deps / sync / fetch-blobs / patch-* / build
├── tools/device/         真机操作：DL 串口、分区备份与写回
└── docs/                 BUILD / FLASHING / FLASH_SYSTEM / DEVICE_NOTES
```

## 这台机器的几个特点

都不是常规问题，第一次碰会花掉一整天：

- **分区有硬件写保护。** `dd` 报成功但数据被丢弃，重启后还是旧镜像。保护做在
  eMMC 的 WP group 上，由 aboot 每次上电置位，只有 CMD29 能解。
- **物理键进不了 recovery。** `aboot` 里 fastboot 命令表整块没被链接，三键只会进
  Android 安全模式。唯一入口是 `adb reboot recovery`。
- **刷坏了靠 DL 模式救。** SBL1 提供的下载模式在 aboot 之前，那时写保护还没置上，
  可以直接写回 system / boot / recovery。
- **原厂 init 是 4.4 的**，7.1 的 init 在它上面建不起属性区，recovery 要把载荷装进
  原厂的 ramdisk。

证据和实测数据在 [`docs/DEVICE_NOTES.md`](docs/DEVICE_NOTES.md)，刷机流程在
[`docs/FLASHING.md`](docs/FLASHING.md)。

## Android 10 的路线

内核走 4.19 主线，不用 3.4 硬撑。计划和三条路线的对比在
[`docs/plan/`](docs/plan/)，内核侧的阶段划分在 kernel 仓的 README。

当前进度：**P0（仓库治理）**。目标是把这四年的构建知识从 CI 的 shell 里搬出来，
让别人 clone 之后能编。之后才是 P1（4.19 的 M0–M1）。

## 许可

设备树、脚本、文档：Apache-2.0，见 [`LICENSE`](LICENSE)。
内核源码与补丁：GPL-2.0（在 kernel 仓）。
京瓷与高通的二进制：不在本仓库，也不再分发。
