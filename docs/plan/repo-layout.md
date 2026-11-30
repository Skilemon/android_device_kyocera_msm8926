# 仓库划分方案（P0 第一步）

> 状态：**待审核，未动任何代码**。你建仓完成后我按第 9 节开工。
> 目标：一个第三方开发者 `git clone` 之后，配好环境、跑一条命令，就能出
> `lineage-17.1-kc01.zip` 和 `lineage-17.1-kyl23.zip`。

---

## 一、结论

**四个仓库，其中三个新建、一个重命名。**

| # | 仓库名 | 动作 | 内容 | 体积 |
|---|---|---|---|---|
| 1 | `android_device_kyocera_msm8926` | **重命名**现有 `kyocera_kyl23_kc-01` | 两个设备的 device 树 + manifests + 脚本 + 文档 | 21 MB |
| 2 | `android_vendor_kyocera_msm8926` | **新建** | blob 清单与 vendor mk（二进制走 Release） | < 1 MB |
| 3 | `android_kernel_kyocera_msm8926` | **新建** | 4.19 内核 + 京瓷 3.4 归档分支 | 大（git ~3 GB） |
| 4 | `android_device_kyocera_msm8926-twrp` | **新建** | TWRP device 树 + wp 模块 | 小 |

四个名字统一为 `<类型>_<厂商>_<平台>`，平台一律 `msm8926`。这样 `repo` 的
local_manifest 里四个 project 一眼看得出是一组，也不会出现"device 叫 8926、
kernel 叫 8226"这种要额外解释的情况。

不需要第五个（manifest 仓库、docs 仓库）——理由见第 3 节。

---

## 二、为什么是这四个

### 判据：变更节奏不同才拆

拆仓库只有一个正当理由：**两类内容的修改频率、审阅人、发布节奏不一样**。
按这个判据过一遍：

| 内容 | 变更频率 | 一起改的时候 | 结论 |
|---|---|---|---|
| device 树（product 配置、fstab、init.rc） | 跟 ROM 版本走 | 几乎总是同时改 | 与 manifests/脚本/文档同仓 |
| vendor blob 清单 | 换一批固件才动一次 | 与 device 树解耦 | **拆** |
| 内核 | 独立版本线（4.19），有自己的一套分支 | 与 device 树解耦 | **拆** |
| TWRP | 已冻结（wp6 可用），跟 ROM 完全不同步 | 从不同时改 | **拆** |
| `local_manifests/*.xml` | 跟 device 树一起改 | 总是同时改 | 留 device 仓 |
| `docs/` | 跟代码一起改 | 总是同时改 | 留 device 仓 |

### 三个不拆的理由

**manifest 不独立**：`local_manifests/kyocera.xml` 描述的是"这个 device 树需要
哪些 project"，两者必须版本一致。放 device 仓的 `manifests/` 目录，`sync.sh`
从本仓库拷到 `.repo/local_manifests/`，clone 一个仓库就自带清单。

**docs 不独立**：`DEVICE_NOTES.md` 330 KB，本身就是"改这块代码时踩的坑"，
和代码同 commit 才有意义（§52 就是这么写的："修这个 bug 时发现的"）。

**vendor 里不塞二进制**：569 个 blob、约 500 MB，入库会让仓库变成不可 clone 的
怪物，也是法律风险（京瓷版权物，我们无权再分发）。**清单入库、二进制走 Release**，
`tools/blobs/extract.py` 从你自己的 `system.img` 提取——这样既合规，第三方也能
从自己的设备复现。

---

## 三、当前仓库怎么办

### 建议：重命名，不新建

`kyocera_kyl23_kc-01` → **`android_device_kyocera_msm8926`**

三个理由：

1. **旧名字把两个设备名焊在一起**，现在要出两个产物，名字里带哪个都不对。
   用平台名 `msm8926` 才准确——它同时覆盖 KC-01（KYV36）和 miraie KYL23。
2. **GitHub 重命名自动 301 重定向**，旧 URL、CI badge、`git remote` 全部继续可用
   （remote 建议你重命名后手动改一次，见第 9 节）。
3. **156 个提交和 330 KB 的设备笔记是资产**，14.1 和 17.1 是同一套硬件描述的两个
   Android 版本，本来就该是分支关系，不是仓库关系。

### 分支：`cm-14.1` 冻结 + `lineage-17.1` 开发

```
现在          main  ─────────────●  (156 commits, 14.1 内容)
               │
第一步          ├─ cm-14.1  ← 冻结标记，只接受修 bug
               └─ lineage-17.1  ← 从这里开始改 17.1，设为默认分支
```

**不保留 `main`**。留着 `main` 会出现"main 到底是哪个版本"的歧义，而 LineageOS
生态的惯例就是分支名 = ROM 版本。

> 注意：重命名仓库后，`.github/workflows/lineage.yml:61` 里的 blob 下载地址
> 硬编码了旧仓库名，要同步改（这是我 P0 的第一个提交）。

---

## 四、四个仓库的目标形态

### 先说清楚：仓库根对应哪一层

现在仓库根是 `local/`，里面装着 `device/kyocera/` 和 `vendor/kyocera/` 两棵树
（CI 就是 `cp -r local/device/kyocera device/` 这么用的）。拆成两个仓库后，
**根会上提一层**：

| 仓库 | 仓库根的内容 | local_manifest 里的 path |
|---|---|---|
| device | `msm8926-common/`、`kc01/`、`kyl23/` | `device/kyocera` |
| vendor | `msm8926-common/` | `vendor/kyocera` |

也就是说 `android_device_kyocera_msm8926` 这个仓库整体就是 AOSP 里的
`device/kyocera/`。这样 `repo sync` 之后目录自动就位，不需要 `cp`，也不会有
"仓库名和落地路径不一致"的困惑。

搬迁时用 `git filter-branch --subdirectory-filter`，历史保留、commit 号会变
（这是预期的，`git log` 里能追到原提交）。

### 1. `android_device_kyocera_msm8926`

```
（仓库根 = AOSP 的 device/kyocera）
├── msm8926-common/          两台共享：平台参数、QCDT、prebuilt、sepolicy
│   ├── BoardConfigCommon.mk
│   ├── msm8926-common.mk
│   ├── prebuilt/{kernel,dtb,stock,twres,kc}
│   └── sepolicy/
├── kc01/                    KC-01 (KYV36, 102.x) 专属
│   ├── BoardConfig.mk       只差一行注释（已实测）
│   ├── device.mk
│   ├── lineage.mk
│   └── rootdir/{fstab.kc01, init.kc01.rc}
├── kyl23/                   miraie KYL23 (201.x) 专属
│   ├── BoardConfig.mk
│   ├── device.mk
│   ├── lineage.mk
│   └── rootdir/{fstab.kyl23, init.kyl23.rc}
├── manifests/kyocera.xml    ← new，local_manifest
├── scripts/                 ← new，七个脚本（见第 8 节）
├── docs/                    DEVICE_NOTES / FLASHING / BUILD(新)
├── tools/                   image / kernel / device / blobs
└── README.md                第一行写明"KC-01 与 KYL23 共用"
```

**默认分支 `lineage-17.1`**，另保留 `cm-14.1`。

### 2. `android_vendor_kyocera_msm8926`

```
（仓库根 = AOSP 的 vendor/kyocera）
└── msm8926-common/
    ├── BoardConfigVendor.mk
    ├── msm8926-common-vendor.mk
    ├── proprietary-files.txt      569 条，含每条的 md5
    └── proprietary/system/etc/audio_policy.conf
```

**默认分支 `lineage-17.1`**，另保留 `cm-14.1`。

Release 附件（不入 git）：

| tag | 内容 | 用途 |
|---|---|---|
| `blobs-v3` | `proprietary-v3.tar.gz`（现有，14.1 用） | 保持不变，CI 已在用 |
| `blobs-17.1` | 重提取的 10 版 blob（P2 阶段产出） | 新 |

### 3. `android_kernel_kyocera_msm8926`

```
arch/arm/boot/dts/qcom/       msm8926-kc01.dts, msm8926-kyl23.dts（我们写）
arch/arm/configs/             lineage_kc01_defconfig, lineage_kyl23_defconfig
drivers/                      4.19 上游 + 我们回移/新写的驱动
Documentation/kyocera/        京瓷改动说明（新增）
```

**分支：**

| 分支 | 内容 | 默认 |
|---|---|---|
| `kc01-4.19` | 4.19 主线 + 平台回移 + 京瓷驱动 | ✅ |
| `kyocera-3.4` | 京瓷 3.4 树 + 现有 `kernel-overlay` / `kernel-patches` 合成 | |
| `linux-4.19.y` | 纯上游镜像，只读，用于 `git diff` | |

**仓库名统一 8926，但源码里的平台标识一个字都不改。** 上游的 dtsi 叫
`qcom-msm8226.dtsi`（平台）、`qcom-msm8926.dtsi`（SoC 变体），CAF 的板级文件叫
`board-8226.c`，`TARGET_SEPOLICY_DIR := msm8226`。这些是内核和 sepolicy 自己的
命名约定，改名会跟上游对不上、打补丁时每次都要冲突。**仓库名是给人看的，
源码标识是给编译器和上游看的，两者不必一致。** README 里用一句话交代即可：
"仓库名取硬件 SKU（MSM8926），内核源码沿用上游的平台名 msm8226"。

### 4. `android_device_kyocera_msm8926-twrp`

```
device/kyocera/msm8926/
├── BoardConfig.mk            recovery 变量（RECOVERY_*, TWRP_*）
├── twrp.fstab
├── init.recovery.rc
├── recovery/                 theme、prebuilt 二进制
└── kc/                       kc_wp 模块源码（从 device 仓 tools/kernel/ 迁来）
```

**分支：`twrp-7.1`**（当前，对应 wp6）。Android 10 的 recovery 后置。

---

## 五、本地文件 → 仓库映射

P0 期间不动这些文件，等仓库建好、按这个表逐个搬。标 **保留** 的是"留在本地但
不入 git"——它们是产物或备份，不是源码。

| 本地路径 | 体积 | 去向 |
|---|---|---|
| `kc01_work/`（除 vendor、kernel-*） | 240 M | **仓库 1**，原地重命名即可 |
| `kc01_work/vendor/` | 1 M | **仓库 2**，`git subtree split` 迁出 |
| `kc01_work/kernel-overlay/` + `kernel-patches/` | 832 K | **仓库 3** 的 `kyocera-3.4` 分支 |
| `kc01_work/tools/kernel/kc_wp/` | 小 | **仓库 4**，副本 |
| `source/kyl23_kernel.tar.gz` 等四个 GPL 包 | 830 M | **仓库 3 的 Release**（GPL 合规载体） |
| `source/kernel/`（2.0 G 树） | 2.0 G | **保留**，3.4 编译树；tarball 已在 Release |
| `source/kernel-kc01/`（444 M 树） | 444 M | **保留**，对照用 |
| `source/kyocera-gpl/{README,SHA256SUMS,diff}` | 200 K | **仓库 3** 的 `Documentation/kyocera/` |
| `source/*.zImage` | 11 M | **仓库 3 的 Release** |
| `stock/`（原厂 boot + system） | 1.4 G | **保留**（回滚依据），另传 Release 备份 |
| `device_dump/`（41 分区） | 749 M | **保留**（救砖命根子），另传 Release 备份 |
| `release/current/` | 40 M | **仓库 4 的 Release**（`twrp-wp6`） |
| `release/history/` | 371 M | **仓库 4 的 Release**（`twrp-history`），本地可删 |
| `lineage14-bringup/*.md` | 100 K | **仓库 1** 的 `docs/bringup-14.1/` |
| `lineage14-bringup/*.zip` | 700 M | **保留**，或传 Release |
| `INDEX.md` `PLAN_*.md` `ANDROID10_*.md` | 200 K | **仓库 1** 的 `docs/plan/` |
| `build/` `ci-out/` `out14/` `rom_fix/` | 8.4 G | **删除**（构建现场，能重建） |
| `_archive/` `blobs-v3/` `ril_probe/` `kc4/` `fix47-patches/` | 135 M | 逐个判断，多数可删（见 INDEX） |
| `system-fix*.img` / `.zip` | 数十 G | **保留**本地，精选几版传 Release |

**原则**：git 里只有**文本源码**（mk、sh、xml、dts、c、md），二进制一律 Release。
唯一的例外是 `prebuilt/` 里那几个必须打进镜像的文件（字体、DTB、kc 工具），
它们是设备树的一部分，不是"产物"。

---

## 六、双设备怎么在一个仓库里出两个产物

这是你特别提到的一点。现有 14.1 已经证明可行，17.1 照搬：

```
lunch lineage_kc01-userdebug   →  lineage-17.1-kc01.zip
lunch lineage_kyl23-userdebug  →  lineage-17.1-kyl23.zip
```

三层结构：

| 层 | 位置 | 两个产品是否共用 |
|---|---|---|
| 平台参数（分区、内核 cmdline、QCDT、sepolicy） | `msm8926-common/` | 共用 |
| product 定义（机型属性、要装哪些包） | `kc01/`、`kyl23/` | 各自一份，共 5 个文件 |
| 运行时配置（fstab、init.rc） | `*/rootdir/` | 各自一份 |

**能通刷是因为 QCDT 里装了两套 DTB。** 现有 `dtb-kyl23.img` 有 40 个
`board=8` 条目指向 8 个 DTB，aboot 按 board id 挑一个。Android 10 要改的是
**内容**——现在 8 个 DTB 全是 KYL23 的标定（侧键 `send_key`），KC-01 装上去
侧键是错的。P1 要出两个 dtb：

| dtb | 侧键 | 触摸 T56 | 电池曲线 |
|---|---|---|---|
| `msm8926-kc01.dtb` | `camera_key` / KEY_CAMERA | KC-01 阈值 `0x3F` | KC-01 数据 |
| `msm8926-kyl23.dtb` | `send_key` / KEY_SEND | KYL23 阈值 `0x46` | KYL23 数据 |

两份打进同一个 QCDT，aboot 自动选——这才是"官方系统通刷"的正确实现，
而不是"凑合能亮"。

---

## 七、分支对齐表

跨仓库的版本对应关系要固定，否则 `repo sync` 会拉到不匹配的组合：

| Android 版本 | device | vendor | kernel | twrp |
|---|---|---|---|---|
| 7.1（现状，冻结） | `cm-14.1` | `cm-14.1` | `kyocera-3.4` | `twrp-7.1` |
| 10（开发） | `lineage-17.1` | `lineage-17.1` | `kc01-4.19` | — |

`manifests/kyocera.xml` 里用 `<default revision="lineage-17.1">`，三个仓库
同一分支名，`repo sync` 一次对齐。

---

## 八、P0 期间我要新增的脚本（七个）

都在仓库 1 的 `scripts/` 下，从现有 200 行 `lineage.yml` 里抽出来：

| 脚本 | 现在在哪 | 作用 |
|---|---|---|
| `deps.sh` | yml 第 84–107 行 | 装 `python2`、`openjdk-8`、`bc` 等；已装则跳过 |
| `sync.sh` | yml 第 118–143 行 | `repo init` + sync，支持 `--no-sync` |
| `fetch-blobs.sh` | yml 第 145 行 | 从 Release 下 tar.gz，校验 sha256 后解到 `vendor/` |
| `patch-blobs.sh` | yml 第 214 行 | `patchelf` 去 TEXTREL |
| `patch-sources.sh` | yml 第 214–230 行 | 打 `frameworks/av` 等上游补丁 |
| `build.sh` | yml 第 379 行 | `brunch kc01` / `brunch kyl23` / `both` |
| `build-kernel.sh` | 无（现在是 prebuilt 短路） | 从仓库 3 编内核 + 打 QCDT |

`build.sh` 是唯一入口：

```bash
./scripts/build.sh kc01          # 出 lineage-17.1-kc01.zip
./scripts/build.sh both          # 两个都出
./scripts/build.sh kyl23 --no-sync --jobs 8
```

CI 从 200 行压到 25 行，只调这个脚本。

**验收标准：改前改后 zip 内容一致。** 文件清单、权限、关键 so 的 md5 全等。
重构把构建搞坏，比不重构更糟。

---

## 九、需要你现在做的（按顺序）

### 第一步：重命名仓库

GitHub → 该仓库 → Settings → Repository name：

```
kyocera_kyl23_kc-01   →   android_device_kyocera_msm8926
```

Description 建议填：

> LineageOS 17.1 device tree for Kyocera KC-01 (KYV36) and miraie KYL23 — MSM8926

### 第二步：新建三个仓库

**都是 empty、不要勾 README / .gitignore / license**（勾了会多一个 commit，
push 时要 force）。

| 仓库名 | 可见性 | Description | License |
|---|---|---|---|
| `android_vendor_kyocera_msm8926` | Public | Proprietary blob manifests for Kyocera KC-01 / KYL23 (MSM8926) — binaries via Releases | 无 |
| `android_kernel_kyocera_msm8926` | Public | Linux 4.19 for Kyocera KC-01 / KYL23 (MSM8926) | GPL-2.0 |
| `android_device_kyocera_msm8926-twrp` | Public | TWRP device tree for Kyocera KC-01 / KYL23 (MSM8926) | Apache-2.0 |

> 内核仓库建空的就行，不要 "Initialize with a template"。我 push 时是
> `git push -u origin kc01-4.19`，第一次推 3 GB 左右，走代理。
>
> 也可以先只建前两个，TWRP 等 P0 后半段再建——但我建议一次建完，省得来回。

### 第三步：告诉我建好了

我会依次做（每一步都是独立 commit，可单独回滚）：

1. 本地 remote 改成新名，推 `cm-14.1` 冻结分支
2. `git subtree split` 把 `vendor/` 拆到仓库 2，推 `cm-14.1`
3. 仓库 1 新建 `lineage-17.1` 分支，改硬编码 URL，加 `manifests/` + `scripts/`
4. 用现有 14.1 跑一遍 `build.sh`，**比对产物**（这是 P0 的验收点）
5. 仓库 3 推 `kyocera-3.4`（现有 overlay + patch），`kc01-4.19` 等 P1 再填
6. 仓库 4 推 `twrp-7.1`

---

## 十、命名已定，只剩两件小事

四个仓库统一用 `msm8926`，已确认。剩下两个不影响建仓的决定，不答我就按默认走：

1. **TWRP 现在建还是 P0 后半段建？** 建议现在建（一次建完省得来回），我已经把
   `android_device_kyocera_msm8926-twrp` 列进第二步的表格里了。

2. **`prebuilt/kernel`（5.5 MB 二进制）留不留？** 现在 14.1 靠它短路内核编译。
   默认：`cm-14.1` 分支保留，`lineage-17.1` 分支删掉、改从仓库 3 编。

---

## 附：为什么不建议第 5、6 个仓库

| 候选 | 不建议的理由 |
|---|---|
| `android_manifest_kyocera` | manifest 与 device 树必须同版本，独立仓库反而容易拉错组合。放 `manifests/` 目录即可 |
| `android_docs_kyocera` | 文档和代码同 commit 才有价值（"改这个 bug 时发现的"），拆出去会失去上下文 |
| `android_kernel_..._3.4` | 3.4 已冻结、不再开发，GPL 合规用 Release 的 tarball 就够；建仓库要推 2 GB 编译树，收益为零 |
| `android_hardware_kyocera` | 现在没有任何 hardware 层代码（相机/音频 HAL 都是 blob），空仓库没意义 |
