# Android 10 + Linux 4.19：B 方案的做法分解

> 状态：分析稿，未改动任何代码。等审核。
> 前置：`ANDROID10_PLAN.md`（三路线对比）已确认走 B。

---

## 0. 三个事实，会直接影响取舍

**① 4.19 已经 EOL 了。** 4.19.325 是这条分支的**终点版本**，2025-01 发布后停止维护。它不是"最新的内核"，而是"最后一版 4.19"。如果换内核的动机里包含"想要长期维护"，4.19 满足不了——真正长期的是 6.1 / 6.6（被承诺维护到 2033 年，因为 Android GKI 压在这两条线上）。

**② Android 10 不要求 4.19。** AOSP 接受 3.4 以上；LineageOS 官方给 OnePlus One（msm8974）的 17.1 用的就是 3.4.113。所以"为了跑 Android 10 必须换内核"不成立。

**③ 主线对 8926 的支持在 6.x，不在 4.19。** 4.19 里没有 `qcom-msm8226.dtsi`，也没有 8226 的时钟表和 regulator 表。4.19 要支持这台机器，实质是从 6.x **往回搬**，不是"打开一个配置项"。

这三点不改变你已经做的选择，但决定了"B 该怎么做才不亏"。

---

## 1. 4.19 的起点：比想象的好，但缺口集中在多媒体

### 1.1 4.19 已经有的（可直接用或稍改）

| 类别 | 4.19 里的东西 | 对 8226 的意义 |
|---|---|---|
| 时钟框架 | `gcc-msm8916.c`、`gcc-msm8974.c`、`mmcc-msm8974.c`、`clk-smd-rpm.c`、`clk-rcg2/pll/branch` | 框架齐全，缺 8226 的**表** |
| 引脚 | `pinctrl-msm8916.c`、`pinctrl-msm8x74.c` | 8226 的 TLMM 与 8x74 同构，加 compatible + 引脚数即可 |
| 电源 | `smd-rpm.c`、`smem.c`、`smd.c`、`smsm.c`、`spm.c` | 8226 用的正是 SMD/SMSM 这套，全在 |
| 显示 | DRM msm：`mdp4` / `mdp5` / `dpu1`，atomic 完整 | **关键**：6.x 把 8226 的 MDSS 注册成 `qcom,msm8226-mdp5`，即走 mdp5 |
| GPU（开源） | `adreno` 驱动含 a305（`revn 307`），固件 `a300_pm4.fw` | freedreno 能跑，但 Android 要 kgsl |
| Android 特性 | binder、ashmem、ion、dm-verity、sdcardfs、SELinux、`uid_sys_stats` | **这是 B 相对 A 的最大优势，全部原生，不用 backport** |
| 远端处理器 | `remoteproc`（mss / wcnss）、`wcnss_ctrl.c` | Modem 与 WiFi 固件加载有基础 |
| 存储 | `sdhci-msm.c`、eMMC 4.5 | 直接可用 |

### 1.2 4.19 没有的（必须自己搬）

| 缺口 | 4.19 状态 | 唯一可行来源 |
|---|---|---|
| `qcom-msm8226.dtsi` / `pm8226.dtsi` / 板级 dts | 无（5.13 才进，6.x 才完善） | 6.16 的 `qcom-msm8926-motorola-peregrine.dts` 等 |
| `gcc-msm8226` / `mmcc-msm8226` 时钟表 | 无 | 6.16 的 `drivers/clk/qcom/gcc-msm8226.c` |
| `rpm-pm8226-regulators` | 无（5.13 才有） | 6.16 |
| mdp5 的 `msm8x26_config` | **无**（6.16 才有，`revision = 1`） | 6.16 的 `mdp5_cfg.c` |
| **kgsl**（Android GLES 必需） | 从来不在主线 | CAF 3.18 / 4.4 / 4.9 |
| **camera_v2**（含 VFE 2.0 / ISPIF / sensor） | 不在主线 | CAF 3.10 / 3.18 / 4.4 |
| **qdsp6v2 音频**（APR / ASM / SLIMBUS） | 不在主线 | CAF 4.4 / 4.9 |
| **ipc_router / bam_dmux**（RIL 依赖） | 不在主线 | CAF 4.4 |
| prima（WiFi 驱动，配 qcwcn HAL） | 不在主线（主线是 `ath/wcn36xx`） | CAF 4.4 |
| 8226 的 cpuidle / AVS / 热区标定 | 无 | CAF 3.10 + 6.16 |

**一句话总结起点**：通用框架和 Android 特性是白送的，**平台表和四大多媒体驱动全要搬**。搬的量决定了 B 的成本。

---

## 2. 四种做法

### B1 · 主线血统
**底树**：`android-4.19-stable`（AOSP common，已含 Android 补丁）
**平台**：从 6.16 回移 msm8226 的 clk / pinctrl / regulator / dtsi
**显示**：回移 `msm8x26_config` 到 mdp5 + 写面板 DSI 驱动 + `drm_hwcomposer`
**GPU**：从 CAF 4.4 搬 kgsl（a3xx 分支）
**相机/音频/Modem**：从 CAF 4.4 搬

| 优 | 劣 |
|---|---|
| 架构最干净，和上游同构，日后能一路升到 6.x | 四大多媒体驱动都要"从 CAF 搬进主线框架"，每次搬都要重写胶水层 |
| 显示可以直接用 AOSP 的 `drm_hwcomposer`，省掉自写 HWC2 | 主线 4.19 的 mdp5 与 6.16 的 mdp5 有 API 差异（catalog、state、atomic 辅助函数），cfg 表不能直接粘 |
| Android 特性零 backport | kgsl 依赖 ion / sync / smmu 的 CAF 变体，和主线版本冲突，是最脏的一块 |

**估**：24–36 人月（全功能）

---

### B2 · CAF 血统
**底树**：CAF `msm-4.19`（LA.UM.7.x，sdm670/sm845 那一代）+ Android 补丁
**平台**：从 CAF 3.10（8226 最后一代）回移时钟/电源，或借 msm8909 的 4.4 代码
**显示**：CAF 4.19 只有 MDP4/5 + SDE，没有 MDP3 —— 仍要回移 mdp5 的 8x26 cfg 或整个 mdss fbdev
**GPU**：kgsl 已在树内，去掉 a5xx/a6xx，补回 a3xx 支持
**相机**：CAF 4.19 的 camera 已迁到 `cam_core` 新架构，8226 的 VFE 2.0 老代码不在 —— 仍要回移
**音频**：`asoc/msm` 在树内，但 8226 的 dai link / clock 要重配

| 优 | 劣 |
|---|---|
| 多媒体栈"同源"，kgsl/camera/audio 的 ioctl 与 Android blob 天然匹配 | 树本身就是给 8x96/8x53 写的，8226 的平台代码一行都没有，回移量和 B1 相当 |
| vendor hook 齐全，HAL 对接省事 | CAF 4.19 的 camera 新架构与 8226 的老 ISP 差两代，回移比"从 3.10 搬到主线"更难 |
| | 树不公开托管，拿的是镜像快照，后续 diff 困难 |

**估**：20–30 人月（全功能）

---

### B3 · 近亲桥接（msm8909）
**思路**：msm8909 与 msm8226 是同代同构——Cortex-A7 四核、Adreno 304/305（同为 a3xx）、MDP3 显示、ISPIF + VFE 2.0、qdsp6v2 音频、WCNSS Pronto、SMD/SMSM。CAF 的 `msm-4.4` 里 **msm8909 的平台代码是完整可用的**。

两种形态：

- **B3a（4.4 直用）**：拿 CAF msm-4.4 的 8909 平台，改板级参数给 8226，得到 **4.4 内核 + Android 10**。Android 10 接受 4.4，多媒体栈现成。
- **B3b（4.4 → 4.19 升版）**：以 8909 的 4.4 代码为蓝本，逐子系统搬到 4.19。本质是把 B1 的"搬运源"从 3.10 换成 4.4——**省掉 3.10→4.x 那一大段 API 断层**。

| 优 | 劣 |
|---|---|
| 四大件是"同代现成"的，不是"两代前的老代码"，胶水层薄很多 | B3a 交出去的是 4.4，不是你要的 4.19 |
| MDP3 + a3xx + VFE2.0 的组合在 8909 上被验证过 | B3b 仍要做 4.4→4.19 的升级，只是起点更好 |
| 显示可以先用 CAF 的 mdss fbdev（配 3.4 那套 HWC），不必一上来就搞 DRM | 8909 的引脚/时钟/PMIC 与 8226 不同，板级要重写 |

**估**：B3a 8–12 人月（全功能）；B3b 16–24 人月（4.19 + 全功能）

---

### B4 · 双轨（执行策略，不是树的选择）
**做法**：Android 10 的 userspace **先在现有 3.4 内核上跑通**（HWC2、SELinux、HAL、分区布局、init），4.19 内核**独立** bring-up（boot → 显示 → 触摸 → 存储 → WiFi），两条线在"内核能替代 3.4"的那天合并。

理由很直接：Android 10 移植的工作量里，**七成在 userspace**，与内核版本无关。HAL、HWC2、SELinux policy、`system-as-root`、1 GB RAM 调优，这些在 3.4 上做完，换内核时原样搬过去。

| 优 | 劣 |
|---|---|
| 内核卡住时，Android 10 仍能交付（3.4 上跑） | 一段时间要维护两套构建 |
| userspace 的坑先踩完，4.19 上线时只剩驱动问题 | 3.4 上要 backport 一些 Android 特性（binder 64 位指针、SELinux ioctl），这部分工作在换内核后作废 |
| 风险分散，任一轨失败不至于全盘皆输 | |

**估**：userspace 轨 6–9 人月；内核轨与 B1/B2/B3 叠加

---

## 3. 横向对比

| | B1 主线 | B2 CAF 4.19 | B3a 8909/4.4 | B3b 8909→4.19 | B4 双轨 |
|---|---|---|---|---|---|
| 最终内核 | 4.19 | 4.19 | **4.4** | 4.19 | 4.19（+3.4 过渡） |
| 平台代码来源 | 6.16 回移 | CAF 3.10 回移 | 8909 现成 | 8909 升版 | 同左 |
| 显示 | mdp5 + DRM | mdss 回移 | mdss fbdev | 回移 | 同左 |
| HWC2 | drm_hwcomposer | 自写/移植 | 移植 3.4 的 HWC | 同左 | 先在 3.4 做 |
| GPU | kgsl 搬 | kgsl 树内 | kgsl 现成 | 搬 | 同左 |
| 相机 | 搬 camera_v2 | 搬老 camera | **现成** | 搬 | 同左 |
| 音频 | 搬 qdsp6v2 | 树内改 | **现成** | 改 | 同左 |
| 与 4.19 的距离 | 0 | 0 | **5 个版本** | 0 | 0 |
| 全功能工期 | 24–36 人月 | 20–30 人月 | **8–12 人月** | 16–24 人月 | 18–28 人月 |
| 主要风险 | kgsl/camera 胶水 | camera 新架构 | 版本号不达标 | 升版工作量 | 双线维护 |

---

## 4. 五块硬骨头

按"能不能绕"排序，不按工作量。

**① 显示** — 不能绕。Android 10 删了 HWC1，必须有 HWC2。好消息是 6.x 已证明 8226 的 MDSS 能被 mdp5 驱动（`msm8x26_config`, `revision = 1`），4.19 补这张表 + 写面板 DSI（这块屏是 720p，`nt35590` 一类的京瓷定制）即可，HWC2 直接用 `drm_hwcomposer`。**这是 B1 最值钱的一条路**，也是唯一能省掉"自写 HWC2"的。

**② GPU** — 绕不开 kgsl。主线 freedreno 能驱动 a305，但 Android 的 `libGLESv2_adreno.so` 只会说 kgsl ioctl，不会说 DRM。除非愿意整套换成 Mesa（Android 上不现实），否则必须把 kgsl 搬过来。kgsl 与 ion/sync/smmu 耦合，是"搬起来最脏"的模块。

**③ 相机** — 可以阶段性放弃。Android 10 允许设备没有相机（CDD 不强制），或者只保留 HAL1 的"能拍"的最低实现。要真做到可用，camera_v2 的 VFE 2.0 + ISPIF + sensor 子模块要整套搬，是四大件里最重的。

**④ 音频** — 不能绕（通话和媒体都要）。qdsp6v2 的 APR/ASM 在新内核上要重接 ASoC 的 dai link，工作量中等，但调试靠耳朵，迭代慢。

**⑤ Modem / RIL** — 不能绕（这是手机）。8226 用 SMD + `ipc_router_smd` + `bam_dmux`，CAF 4.4 有现成的，搬到 4.19 主要是 `skb` / `netdev` / `rpmsg` 接口适配。RIL 库本身（`libril-qc-qmi-1`）是用户态，与内核版本无关，可以继续用。

---

## 5. 不论选哪条，执行顺序都一样

| 里程碑 | 内容 | 判定标准 |
|---|---|---|
| **M0** | 4.19 能 boot 到串口 console | `ttyHSL0` 打出 `Linux version 4.19.x`，进 initramfs shell |
| **M1** | 存储 + 显示 + 触摸 | 能挂 `/system`，屏亮，能读到 `/dev/input/event*` |
| **M2** | Android 10 userspace 起 | `system-as-root` 生效，zygote 起，`surfaceflinger` 不崩 |
| **M3** | WiFi + 音频 | 能连 AP，能出声 |
| **M4** | 相机 + 通话 | 能拍照，能打接电话 |

M0–M1 是"内核能不能用"，M2 是"Android 能不能起"，M3–M4 是"能不能当手机用"。**建议每个里程碑单独验收，不要一口气做到 M4 再看结果。**

三个工程细节，M0 之前就要定：

1. **DTB 打包格式**：`stock/boot.img` 的 `second_size = 0`，但 kernel+ramdisk 之后紧跟 `QCDT`（magic `51434454`）。aboot 认的是这个追加块，不是标准 second 区。4.19 编出的 dtb 必须用 `dtbTool` 打成 QCDT 再塞进 boot.img，否则 aboot 找不到 dtb，直接不进内核。
2. **分区**：system 1.37 GiB、无 vendor 分区。Android 10 走 `system-as-root` 且把 vendor 文件放 `/system/vendor`（非 Treble 模式），不改分区表。
3. **内存**：1 GB。Android 10 必须开 `ro.config.low_ram=true` + zram + `lz4` 压缩，否则开机就 OOM。

---

## 6. 需要你决定

1. **血统选哪条**：B1（主线，最干净但最贵）/ B2（CAF，多媒体顺手但树不公开）/ B3（8909，最省但要么交 4.4、要么多一段升版）。
2. **能否接受 B3a 交 4.4**：如果目标是"Android 10 能用"，4.4 是性价比最高的答案，工期只有 4.19 的三分之一。
3. **是否采用 B4 双轨**：先让 Android 10 在 3.4 上跑通，再换内核。这是我建议的执行方式，与血统选择不冲突。
4. **MVP 边界**：M0–M3（能开机、能上网、能出声、不能拍照不能通话）是否可作为第一阶段交付？
5. **4.19 的坚持程度**：如果"必须是 4.19"是硬约束，我按 B1 出 P0 清单；如果"要一个比 3.4 新、能长期维护的内核"才是真需求，那 6.6 反而比 4.19 更符合——4.19 已经 EOL 了。

审核后我出下一步：选定路线的仓库结构、分支策略、M0 的逐条命令与验收脚本。
