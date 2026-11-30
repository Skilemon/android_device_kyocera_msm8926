# KC-01 升级 Android 10：内核路线评估

草案 v0.1 · 2026-11-30 · 待审核，未动任何代码

---

## 0. 结论先行

**4.19.y 在 MSM8926 上不存在可用的移植，选它不是"升级内核"，是从零写一个 BSP。**

Android 10 也不要求 4.19：AOSP 官方接受 4.4 及以上，而 LineageOS 官方给 OnePlus One（msm8974）出的 17.1 和 18.1，内核一直是 **3.4**。

所以建议把两件事拆开：

| | 建议 |
|---|---|
| Android 10 适配 | **沿用现有 3.4 内核**，走 LineageOS 17.1 legacy 路线 |
| 内核升级 | 单独立项，目标是 **6.1/6.6 主线 + msm8226-mainline**，不是 4.19 |

下面给依据。

---

## 1. 前提核查：4.19.y 与 MSM8926 的真实关系

你说的"MSM8926 的 4.19.y 到了 4.19.325"，实际情况是：**4.19.y 这个 LTS 分支本身维护到 4.19.325，和 MSM8926 没有关系**。

| 事实 | 证据 |
|---|---|
| 主线 4.19（2018-10 ~ 2020-12）**没有** `qcom-msm8226.dtsi` | 这个文件 2021-04-18 才首次提交（Bartosz Dudziak，Samsung Galaxy S III Neo 系列），5.13 合入；提交说明写得很清楚："basic nodes … for booting up to the serial console" |
| 4.19 里也没有 msm8226 的 gcc 时钟、pinctrl、rpm/regulator、USB PHY | 这些是同批 5.13 才进的 |
| CAF `msm-4.19` 不含 msm8226 | 那一代（LA.UM.7.x/8.x）面向 sdm845/sm8150 之后，msm8226 在 CAF 的最后一代是 3.10（LA.BR.1.2.x） |
| msm8926 的主线 DTS 更晚 | Sony Xperia M2（MSM8926）的 initial DTS 2026-07 才进 7.3 |
| 唯一活跃的 msm8226 现代内核 | `github.com/msm8226-mainline/linux`，postmarketOS 用，当前 **6.16.12** |

也就是说，要在 4.19 上跑起来，第一步不是"适配"，而是把 5.13～6.x 的平台代码**反向移植六七年**，然后再解决显示、GPU、相机、音频这四个高通专有栈——它们**从来不在主线**。

---

## 2. 现有资料盘点

### 2.1 手上的 3.4 树（两台各一份，完整 BSP）

`source/kernel/`（KYL23，编译用）与 `source/kernel-kc01/`（原样）。驱动栈齐全：

| 子系统 | 目录 | 说明 |
|---|---|---|
| 显示 | `drivers/video/msm/mdss/` | MDP3 + DSI v2，面板 `nt35590_720p_video` |
| GPU | `drivers/gpu/msm/` | kgsl，Adreno 305（a3xx） |
| 相机 | `drivers/media/platform/msm/camera_v2/` | ISP/ISPIF/gemini/jpeg_10/pproc/sensor |
| 音频 | `sound/soc/msm/qdsp6v2/` | ADSP + WCD9306，带 ACDB |
| 无线 | `drivers/net/wireless/bcmdhd/` | BCM4330/WCN3660，含京瓷 nvram |
| 传感器 | `drivers/sensors/` | sfh7776、yas53x、bma25x、sensors_class |
| 触摸 | `drivers/input/touchscreen/` | `atmel_mxt_kc`（京瓷定制参数表） |
| 调制解调 | `mach-msm/` + `drivers/usb/gadget/` | SMD/DIAG/RMNET，RIL 走 `/dev/smd*` |

这棵树已经被验证过：fix72 起设备上跑的就是它编出来的内核，7.1 系统的相机、GPS、手电筒、WiFi、通话都在工作。

### 2.2 设备硬约束

| 项 | 值 | 影响 |
|---|---|---|
| RAM | 1 GB（`heapgrowthlimit=96m`，`heapsize=256m`） | Android 10 在 1 GB 上必须走 low-RAM 配置，17.1 官方设备里 1 GB 的很少 |
| system 分区 | 1,472,179,712 B（1.37 GiB） | 17.1 的 arm 镜像通常 1.2–1.8 GB，需要裁掉 AOSP 里能裁的 |
| boot 分区 | 16 MiB | 3.4 内核 5.7 MB + ramdisk，够；4.19/6.x 内核更大，仍够但余量小 |
| vendor 分区 | **没有** | 非 Treble 设备，Android 10 必须走 legacy HAL + `/system/vendor` |
| 架构 | armeabi-v7a（32 位） | 上游 17.1 支持 arm，但很多新 HAL 只出 64 位，需要挑版本 |

### 2.3 新内核侧可借用的资源

| 资源 | 状态 | 可用性 |
|---|---|---|
| `msm8226-mainline/linux`（6.16） | Display / GPU / WiFi / GPS **可用**，Audio / Modem **Broken**，Camera **Partial**，Suspend **Broken** | 作为 6.x 路线的底座，但打电话和放声音这两件事没解决 |
| 主线 4.19 | 无 msm8226 | 不可用 |
| CAF msm-4.19 | 无 msm8226 | 不可用 |

---

## 3. Android 10 对内核对真实要求

| 说法 | 实际情况 |
|---|---|
| "Android 10 最低内核 4.9" | 那是 **Treble 新设备**的要求。AOSP 文档明确 4.4 也支持（限"9 升 10 且要 APEX"的设备）；4.9/4.14/4.19 是推荐档 |
| "必须 4.19" | 不成立。LineageOS 官方 OnePlus One（msm8974，Snapdragon 801）**17.1 与 18.1 都用 3.4 内核** |
| "非 Treble 跑不了 10" | 不成立。msm8974 全系（一加一、Galaxy S5、Xperia Z 系列）都是非 Treble，17.1 官方支持 |
| 3.4 上缺什么 | 缺的是 userspace 适配（HWC2、SELinux 策略、init 语法），不是内核能力。binder/ashmem/ion/sdcardfs 3.4 全有 |

真正的门槛在**显示栈**：Android 9 起移除 HWC1，10 必须 HWC2。msm8974 的解法是 LineageOS 维护的 legacy HWC2（基于原厂 mdss/fb 驱动写），这条路 msm8226 可以照抄——因为两者的 `drivers/video/msm/mdss` 同源。

---

## 4. 路线对比

| | A. 3.4 + 17.1（推荐） | B. 4.19 主线 | C. 6.x 主线 |
|---|---|---|---|
| 平台代码 | 现成，全 | **零**，需从 5.13+ 回移 | 现成（msm8226-mainline） |
| 显示 | 原厂 mdss + 自写 HWC2 | 要写 MDP3 DRM 驱动（主线至今 partial） | DRM/MDP3 可用，但 Android 的 gralloc/HWC2 要重写 |
| GPU | kgsl（现成） | 需把 kgsl 从 3.4 移植（API 跨 6 个大版本） | 无 kgsl，只有 freedreno；Android 10 的 QCOM gralloc 不认 |
| 相机 | camera_v2（现成，HAL1 可用） | 需移植 camera_v2（重） | 主线无 camera_v2，pmOS 也只是 partial |
| 音频/通话 | qdsp6v2 + RIL（现成，已在用） | 需移植 | **pmOS 明确 Broken** |
| 成功率 | 高（同代设备有大量先例） | 无先例 | 无先例（Android 侧） |
| 粗估工作量 | 3–6 人月 | 12–20 人月 | 12–18 人月 |
| 得到什么 | 能用、能打电话的 Android 10 | 一个可能点不亮屏的实验内核 | 一个跑 Wayland 的系统（Android 仍远） |

结论：**B 和 C 都不是"适配"，是把 Android 的专有栈重写一遍**。对一个 2015 年的 1 GB 设备，投入产出比不成立。

---

## 5. 推荐路线 A 的阶段计划

前提：`device/kyocera/*` 从 14.1 迁到 `lineage-17.1` 分支，内核保持 3.4（fix72 #25 那棵）。

| 阶段 | 目标 | 验收标准 | 粗估 |
|---|---|---|---|
| **P0 构建骨架** | 17.1 分支的 device tree、`lineage_kc01-userdebug` 能出 zip | `brunch kc01` 成功，zip 能刷进 system 分区不报错 | 1–2 周 |
| **P1 点亮** | init、surfaceflinger、HWC2、触摸、按键 | 开机进桌面，滑动跟手，亮度可调，侧键映射正确（用 KC-01 树的 `camera_key`） | 3–5 周 |
| **P2 通信** | RIL、WiFi、BT、音频、通话 | 能打电话、收发短信、WiFi 上网、外放与听筒有声 | 3–5 周 |
| **P3 外设** | 相机（HAL1）、传感器、GPS、手电筒 | 拍照出图、自动旋转、定位出坐标、磁贴点灯 | 2–4 周 |
| **P4 收尾** | SELinux、稳定性、OTA | `getenforce` 为 Enforcing 且无大面积 denial；连续 72 小时无重启 | 2–4 周 |
| **P5 性能** | 1 GB RAM 适配 | 开 3 个常用应用不 OOM；zram + low_ram 配置 | 1–2 周 |

风险点（按严重度）：

1. **HWC2**——msm8974 有现成实现可抄，但 msm8226 是 MDP3（msm8974 是 MDP4），寄存器层面要改，这是 P1 的主要不确定性。
2. **SELinux**——非 Treble 设备策略要自己写，容易卡在"能开机但服务起不来"。
3. **1 GB RAM**——17.1 官方最低设备多在 2 GB；可能要长期停在"能用但慢"。
4. **32 位**——部分 17.1 组件只出 64 位，需要降版本或自编。

---

## 6. 如果仍然要走 4.19：完整清单

先说明代价，再决定。以下每一项都是"从无到有"：

### 6.1 平台 backport（从 6.x 反向移植到 4.19）

| 模块 | 上游首次支持 | 回移难度 |
|---|---|---|
| `qcom-msm8226.dtsi` | 5.13 | 中（结构变化大，但要重写） |
| `gcc-msm8226` 时钟 | 5.13 | 中 |
| `pinctrl-msm8226` | 5.13 | 低-中 |
| rpm / rpm-regulator（pm8226） | 5.13+ | 高（rpm 框架在 5.x 重写过） |
| `sdhci-msm`（eMMC/SD） | 4.19 有通用版，需加 msm8226 兼容 | 低 |
| USB HS PHY（msm8226） | 5.13 | 中 |
| `wcnss`（WiFi/BT 供电与固件加载） | 5.x | 高 |
| `mdss` / MDP3 DRM | **至今 partial** | 极高，可能做不出来 |

### 6.2 专有栈移植（主线从来没有）

| 模块 | 代码量级 | 难点 |
|---|---|---|
| kgsl（Adreno 305） | ~4 万行 | 3.4 → 4.19 之间 dma-buf、sync、iommu、clk、mm 全变了，等于重写 |
| camera_v2 | ~10 万行 | V4L2 框架大改，ISP 固件接口不变但注册方式全变 |
| qdsp6v2 音频 | ~5 万行 | ASoC 大改（DPCM、component 化），ADSP 接口要重接 |
| bcmdhd | ~3 万行 | cfg80211 API 变化，可改但工作量大 |
| 京瓷传感器/触摸 | 小 | 需改 iio/input 注册方式 |

### 6.3 里程碑与判据

| 里程碑 | 判据 | 如果达不到 |
|---|---|---|
| M0 串口 | 4.19 起来，`ttyHSL0` 有输出 | 平台 backport 失败，项目终止 |
| M1 存储 | eMMC 挂载 rootfs | — |
| M2 显示 | framebuffer 有画面（simple-framebuffer） | MDP3 DRM 写不出来时，Android 无解 |
| M3 Android 起 | init → zygote → surfaceflinger（需要 kgsl + HWC2） | 最可能卡死在这里 |
| M4 通信 | RIL + audio | pmOS 至今 Broken，无参考 |

**我的判断：M3 之后的成功率低于 20%，且需要全职投入半年以上。**

---

## 7. 待你决策

1. **主线选哪条**：A（3.4 + 17.1）/ B（4.19）/ C（6.x）？
2. 如果选 A，目标版本定 **17.1（Android 10）** 还是直接 **18.1（Android 11）**？两者在 3.4 上难度接近，18.1 的 HWC2 要求一样。
3. 是否能接受 **1 GB RAM** 带来的性能妥协（可能长期停在"能日常用但慢"）？
4. 内核升级要不要作为**独立长期项目**保留（6.1/6.6 + msm8226-mainline），不与 Android 10 绑定？

审核通过后我再出 P0 的具体执行清单（分支、要改的文件、构建参数），不动现有 7.1 的任何东西。
