# B1 开发计划：Linux 4.19 主线 + Android 10

> 状态：计划稿，等你审核。未改动任何现有构建。
> 前置：`ANDROID10_KERNEL_OPTIONS.md`（B1 定义）、`DEVICE_NOTES.md` §54（两棵原厂树）。

---

## 0. 这份计划要解决两件事

| | 目标 | 判定 |
|---|---|---|
| **技术** | 4.19 内核 + Android 10 跑在这台机器上 | M0–M4 逐段验收 |
| **工程** | 任何人 clone 后 `./build.sh` 就能出包 | 干净容器里零手工步骤 |

第二件事不是"顺便做"，**它是 P0，排在第一**。理由在下面第 1 节。

---

## 1. 现状诊断：为什么现在 clone 下来编不了

我核了一遍仓库和 CI。当前编译的真相有 **60% 藏在 `.github/workflows/lineage.yml` 的 200 行 shell 里**，不在仓库的任何脚本中。具体缺口：

| 缺的东西 | 现在怎么绕过 | 第三方 clone 后的后果 |
|---|---|---|
| `local_manifests/kyocera.xml` | CI 里 heredoc 现写 | `repo sync` 后缺 `device/qcom/common`，lunch 报 "Can not locate config makefile" |
| 一键构建脚本 | CI 里 7 个 step 串起来 | 要读 200 行 yml 才能拼出顺序 |
| 环境依赖清单 | CI 里 30 行 `apt install` | 缺 `python2`/`openjdk-8`，报错在 40 分钟后 |
| blobs 下载 + 校验 | CI 里裸 curl + 8 次重试 | 不知道从哪拿，也不知道拿到的对不对 |
| blob 后处理（`patchelf` 去 TEXTREL） | CI 里一个 step | 相机 HAL `dlopen` 失败，日志是 `has text relocations` |
| Git LFS prebuilts | CI 里 `git lfs pull` | 构建到 89% 报 `error in opening zip file`（WebView 是 133 字节指针） |
| `patches/` 的应用 | CI 里 for 循环 | 不 apply 就编，BT 和 torch 全坏 |
| 内核构建 | `TARGET_PREBUILT_KERNEL` 直接短路，`kernel-overlay` 怎么套上去只写在文档叙述里 | 改不了内核，只能改二进制 |
| 版本锁定 | `repo init -b cm-14.1` 是浮动分支 | 半年后 clone，编出来的东西和你手上的不一样 |
| `BUILD.md` | README 的"本地构建"只讲 TWRP | 新人不看 DEVICE_NOTES 就不知道从哪开始 |

**结论**：仓库现在是"设备树 + 一堆二进制"，不是"可复现的构建系统"。B1 要动内核，如果不先把这层补上，4.19 的内核会以同样的方式变成"只有你会编"。

---

## 2. 阶段划分

| 阶段 | 内容 | 工期（单人） | 交付物 |
|---|---|---|---|
| **P0** | 仓库工程化，现有 14.1 构建可复现 | 2–3 周 | `build.sh`、`BUILD.md`、manifest、CI 瘦身 |
| **P1** | 4.19 内核 M0（boot）+ M1（显示/触摸/存储） | 3–4 个月 | `kernel/` 仓库 + 可开机镜像 |
| **P2** | Android 10 userspace（HWC2、SELinux、HAL） | 4–5 个月 | 能进桌面 |
| **P3** | 多媒体（WiFi、音频、相机、RIL） | 5–7 个月 | 能当手机用 |
| **P4** | 稳定性、性能、开源收尾 | 2–3 个月 | 可发布版本 |

合计 **16–22 个月**（含 30% 返工余量）。两人并行可压到 11–14 个月，代价是接口对齐成本。

P0 必须在 P1 之前完成，因为 P1 的每个里程碑都要靠它来"可复现地刷机验证"。

---

## 3. P0：仓库工程化（先做，且不改产物）

### 3.1 原则

**只做加法，不改现有行为。** 每条改动都要用"改前 / 改后产出的 zip 内容一致"来验收。重构把构建搞坏了，比不重构更糟。

### 3.2 交付清单

```
新增：
  build.sh                      一键：sync / 布置 / 取包 / patch / lunch / mka
  scripts/deps.sh               依赖安装（apt 清单，Ubuntu 22.04）
  scripts/sync.sh               repo init + local_manifest + sync
  scripts/fetch-blobs.sh        下载 + sha256 校验 + 解包 + chmod
  scripts/patch-blobs.sh        patchelf 去 TEXTREL（幂等）
  scripts/patch-sources.sh      apply device/.../patches/*.patch（幂等）
  scripts/build-kernel.sh       京瓷 3.4 源码 + overlay + patches → prebuilt/kernel
  manifests/kyocera.xml         local_manifest（锁 commit）
  blobs/SHA256SUMS              blobs 归档的校验值
  docs/BUILD.md                 从零到出包，含每个已知坑
  Dockerfile                    ubuntu:22.04 + 全依赖，可 docker build 直接编
  LICENSE                       Apache-2.0（我们的代码）
  NOTICE                        内核 GPLv2 + blobs 不可再分发声明

修改：
  .github/workflows/lineage.yml 从 200 行降到 ~25 行，只调 build.sh
  README.md                     "本地构建"指向 docs/BUILD.md
```

### 3.3 关键设计

**① `build.sh` 的接口**

```bash
./build.sh                 # 全流程：sync → build → 出 zip
./build.sh --no-sync       # 跳过 sync（树已在）
./build.sh kernel          # 只编内核，产出 prebuilt/kernel
./build.sh check           # 只跑输入检查（不编）
```

`--no-sync` 是刚需：sync 35 GB 要 20 分钟，改一行 device tree 不该重来。

**② manifest 锁版本**

`repo init -b cm-14.1` 是浮动分支，会随上游漂移。改成：

```bash
repo init -u https://github.com/LineageOS/android -b cm-14.1
repo sync -c ...
# 同步后立刻固化
repo manifest -r -o manifests/kyocera-pinned.xml
```

仓库里存 `kyocera-pinned.xml`（带每个 project 的 commit id），`build.sh` 默认用它做 `repo init -m`。这样半年后 clone 也能复现今天的结果。

**③ blobs 的分发与合规**

保持"Release 附件 + sha256"的方案，但把话说清楚：

- 二进制**不入库**：它们是京瓷的版权物，我们无权再分发
- 但**提取路径必须完整**：`tools/blobs/extract.py` 已有，`docs/BUILD.md` 里要写出"从你自己的 `system.img` 提取"的完整步骤
- `NOTICE` 里写明：仓库内的 Apache-2.0 只覆盖我们写的代码；内核是 GPLv2（京瓷源码 + 我们的补丁，补丁公开即合规）；blobs 归京瓷

这一条同时解决"开源"和"合规"：**别人拿不到我们的 blob，但能从自己的设备里提出同样的东西**。

**④ 内核构建脚本**

现在 `kernel-overlay` + `kernel-patches` 怎么套到京瓷源码上，只写在 DEVICE_NOTES 的叙述里。`scripts/build-kernel.sh` 要把它变成代码：

```bash
# 1. 解包京瓷源码（或从 kernel/ 仓库 checkout）
# 2. rsync kernel-overlay/ 覆盖到源码树
# 3. for p in kernel-patches/*.patch; do patch -p1 < $p; done
# 4. make ARCH=arm CROSS_COMPILE=... msm8926-kyocera_defconfig
# 5. make -j$(nproc) zImage
# 6. cp arch/arm/boot/zImage prebuilt/kernel
# 7. 打印 md5，与仓库里记录的值比对
```

验收标准：**跑一遍，产出的 `prebuilt/kernel` 与仓库里的二进制 md5 一致**（或至少 `.text` 一致，strip 差异可以接受）。

### 3.4 P0 验收

| 检查 | 方法 |
|---|---|
| 干净环境可编 | 在全新 `ubuntu:22.04` 容器里 `git clone && ./build.sh`，出 zip |
| 产物未变 | 改前 / 改后的 zip 解包，文件清单 + 权限 + 关键 so 的 md5 全等 |
| 内核可重现 | `./build.sh kernel` 产出的 `prebuilt/kernel` 与入库值一致 |
| 文档自洽 | 找一台没参与过的机器，只读 `docs/BUILD.md` 走一遍 |

---

## 4. P1：4.19 内核 bring-up

### 4.1 内核仓库

新建独立仓库 **`kernel_kyocera_msm8226`**，不塞进 device tree 仓库（后者 218 MB，内核树 2 GB，生命周期和 CI 缓存都不同）。

```
kernel_kyocera_msm8226/
├── arch/arm/boot/dts/qcom/
│   ├── qcom-msm8926-kyocera-kc01.dts        KC-01 板级（新写）
│   └── qcom-msm8926-kyocera-kyl23.dts       KYL23 板级
├── arch/arm/configs/
│   └── kc01_defconfig                       由 qcom_defconfig 派生
├── kc/                                      京瓷私有件（从 3.4 迁过来的）
│   ├── touchscreen/atmel_mxt_kc.c
│   ├── sensors/sfh7776.c
│   └── usb/gadget/f_kc_serial.c
└── kc-patches/                              相对 4.19.325 的增量
```

分支策略：

| 分支 | 内容 |
|---|---|
| `vendor-4.19.325` | 纯上游快照，只读，用于 diff |
| `android-4.19` | `android-4.19-stable` + Android 补丁（binder/ion/ashmem 原生） |
| `kc01` | 在上面加平台回移 + 京瓷件，**日常开发分支** |

`kc01` 的每个提交都要能 `git rebase` 到新的 `android-4.19` 上——这是"能长期跟上游"的唯一保证。

### 4.2 M0：能 boot 到 console（4–6 周）

目标：`ttyHSL0` 打出 `Linux version 4.19.325`，进 initramfs shell。**不带显示、不带 Android。**

| # | 任务 | 来源 | 验收 |
|---|---|---|---|
| 1 | `qcom-msm8926-kyocera-kc01.dts` 骨架 | 6.16 的 `qcom-msm8926-motorola-peregrine.dts` | dtc 编译通过，QCDT 打包后 aboot 能加载 |
| 2 | `gcc-msm8226.c` 时钟表 | 6.16 `drivers/clk/qcom/gcc-msm8226.c` | `clk_summary` 里 UART/ SDC 时钟有频率 |
| 3 | `pinctrl` 8226 | 复用 `pinctrl-msm8x74.c` | UART TX/RX 引脚复用生效，串口有输出 |
| 4 | `rpm-pm8226-regulators` | 6.16 `pm8226.dtsi` + `qcom_smd-regulator` | `regulator_summary` 里 SMPS/LDO 电压正确 |
| 5 | `smem` / `smd` / `smsm` / `spm` | 4.19 现成 + 6.16 的 dt 参数 | RPM 通信成功（`/sys/kernel/debug/rpm_requests`） |
| 6 | eMMC（`sdhci-msm`） | 4.19 现成 + 6.16 的 dt | 能读分区表（`cat /proc/partitions`） |
| 7 | QCDT 打包 | `dtbTool` + 现有 `mkqcdt.py` | `boot.img` 里 QCDT 表项 40 条，本机键指向正确 DTB |

**M0 的坑**：`stock/boot.img` 的 `second_size = 0`，但 kernel+ramdisk 后紧跟 QCDT（magic `51434454`），aboot 认这个追加块。4.19 的 dtb 必须打成 QCDT，不能指望 appended dtb。

### 4.3 M1：显示 + 触摸 + 存储（6–8 周）

| # | 任务 | 来源 | 验收 |
|---|---|---|---|
| 8 | mdp5 的 `msm8x26_config` | 6.16 `mdp5_cfg.c`（`revision = 1`） | `dmesg` 里 mdp5 probe 成功，无 "unknown chip" |
| 9 | DSI 面板驱动 | 3.4 的 panel 初始化序列 + DRM `panel-mipi-dsi` 框架 | 屏亮，`modetest` 能出图 |
| 10 | 背光（`pwm-backlight` 或 `qcom,wled`） | 3.4 的 `lm3630`/`ktd` 驱动 | 亮度可调 |
| 11 | 触摸（`atmel_mxt_ts`） | 京瓷 `atmel_mxt_kc.c` 改造成 mainline 驱动 | `/dev/input/event*` 有坐标 |
| 12 | 侧键（`gpio-keys`） | 6.16 的 `msm8226-720p-mtp.dtsi` 侧键段 | 音量/电源键有事件 |
| 13 | 传感器（`sfh7776`、`bma2x2`、`akm`） | 京瓷驱动改造 / IIO 框架 | `iio:device*` 有数据 |

**M1 的坑**：KC-01 的面板是京瓷定制（720p，`nt35590` 一类），主线没有现成驱动。初始化序列可以从 3.4 的 `mdss_dsi_panel.c` 里逐条抄，但电源时序和背光要重写。

### 4.4 每个提交的验收脚本

内核提交不能靠"看起来对"。仓库里带 `scripts/verify.sh`：

```bash
# 1. 编过（含 W=1，把新警告当错误）
# 2. dtc 编译 dts 无 warning
# 3. QCDT 表项数 = 40，本机键存在
# 4. 真机：串口有 banner，dmesg 无 oops
```

---

## 5. P2：Android 10 userspace（4–5 个月）

内核能显示之后才开始。这一段与内核版本无关，工作量占全项目四成。

| 任务 | 说明 |
|---|---|
| LineageOS 17.1 device tree | 从 14.1 的 `device/kyocera/*` 派生，`lineage-17.1` 分支 |
| `system-as-root` + 分区布局 | 无 vendor 分区，vendor 文件放 `/system/vendor`（非 Treble 模式） |
| HWC2 | `drm_hwcomposer` + 设备配置；替代 14.1 的 `hwcomposer.msm8226` |
| gralloc | 4.19 有 ion，可继续用 4.4 的 `gralloc.msm8226`（需验 ioctl 兼容） |
| SELinux | 17.1 的 policy 比 14.1 严，先 permissive 跑通，再逐条收紧 |
| 1 GB RAM | `ro.config.low_ram` + zram（lz4）+ 冻结后台 |
| 4.4 blob 兼容 | bionic 在 10 上更严（namespace、TLS），可能需要 shim |

**这一段最大的未知**：4.4 的 HAL blob 在 Android 10 的 bionic 下能不能加载。现有 14.1 已经证明"3.4 内核 + 4.4 blob"可行，但 10 的 linker namespace 和 `libc` 符号更严。如果卡住，退路是只保留能跑的 HAL（显示 + 音频），相机/RIL 后置。

---

## 6. P3：多媒体（5–7 个月）

按"能不能先不要"排序：

| 顺序 | 模块 | 可延后 | 说明 |
|---|---|---|---|
| 1 | WiFi（`prima` 或 `wcn36xx`） | 否 | 没网等于不能用 |
| 2 | 音频（`qdsp6v2`） | 否 | 通话和媒体都要 |
| 3 | RIL（`ipc_router`/`bam_dmux`） | 可延到"能上网"之后 | 数据优先于通话 |
| 4 | 相机（`camera_v2`） | 可延到最后 | CDD 不强制，MVP 可以没有 |
| 5 | GPU（`kgsl`） | 可延后（软件渲染先顶着） | 720p 软渲染能用，就是慢 |

---

## 7. 风险与回退

| 风险 | 概率 | 影响 | 回退 |
|---|---|---|---|
| kgsl 搬不过来，GPU 无加速 | 中 | 界面卡顿 | 软渲染 + 降动画；或停在 14.1 |
| 4.4 blob 在 Android 10 上加载失败 | 中高 | HAL 起不来 | 逐库 shim；或砍掉对应功能 |
| 相机彻底做不出来 | 中 | 无拍照 | 接受，MVP 不含相机 |
| mdp5 认不出 8226 的 MDP | 低 | 无显示 | 退回 6.16 的 mdp5 驱动整体回移 |
| 1 GB RAM 跑不动 10 | 中 | 体验差 | 冻结后台 + zram；或退 17.1 的 Go 配置 |

**总回退**：4.19 这条线任何一段走不通，现有 14.1（3.4 内核）仍然可用，`main` 分支不动。这是 P0 要保住的底线——**重构不能把现有能用的东西弄坏**。

---

## 8. 开源与合规

| 对象 | 许可 | 义务 |
|---|---|---|
| 我们的 device tree / 脚本 | Apache-2.0 | 保留 NOTICE |
| 4.19 内核（含我们的补丁） | GPLv2 | **源码必须公开**，`kernel_kyocera_msm8226` 仓库即履行 |
| 京瓷 3.4 源码 | GPLv2（京瓷发布） | 保留原版权头，不删不改 |
| 京瓷 blobs | 专有 | **不入库、不再分发**；提供从自有设备提取的脚本 |

`NOTICE` 要写清这三层，避免有人以为整个仓库都是 Apache-2.0。

---

## 9. 待你确认

1. **P0 先做、且"不改产物"** —— 同意吗？这决定我是先花 2–3 周把仓库理干净，还是直接开内核。
2. **内核独立仓库**（`kernel_kyocera_msm8226`）还是放现有仓库子目录？我推荐独立。
3. **基线用 `android-4.19-stable`**（含 Android 补丁，省掉 binder/ion 的 backport）—— 同意吗？
4. **blobs 继续走 Release + sha256**，不入库 —— 同意吗？（这是合规上的唯一可行解）
5. **MVP 边界**：M0–M3（能开机、能上网、能出声，不能拍照不能通话）作为第一阶段交付 —— 接受吗？
6. **时间预期**：单人 16–22 个月，两人 11–14 个月 —— 这个量级你能接受吗？如果不能，我建议回 B3a（4.4，8–12 人月）。

确认后我从 P0 的第 1 个提交开始：`manifests/kyocera.xml` + `scripts/sync.sh`，然后用现有 14.1 跑一遍，证明产物没变。
