# tools/ — 真机操作

这里的脚本只做一件事：和这台机器通信。分区备份、写回、DL 模式（SBL1）串口、
进 recovery 的兜底手段——都需要插着设备才能跑。

镜像组装、blob 提取和内核模块都不在这里，它们跟着各自的使用者走了：

| 原来的目录 | 现在在哪 |
|---|---|
| `image/`（`mkhybrid.py`、`check_image.py`、`repack_bootimg.py` …） | [TWRP 仓 · `tools/image/`](https://github.com/Skilemon/android_device_kyocera_msm8926-twrp/tree/twrp-7.1/tools/image) |
| `flash/`（`wpcheck.sh`、`wp_fix.sh`） | [TWRP 仓 · `tools/flash/`](https://github.com/Skilemon/android_device_kyocera_msm8926-twrp/tree/twrp-7.1/tools/flash) |
| `kernel/`（`kc_wp/`、`patch_modversions.py`） | [TWRP 仓 · `tools/kernel/`](https://github.com/Skilemon/android_device_kyocera_msm8926-twrp/tree/twrp-7.1/tools/kernel) |
| `blobs/`（`extract.py`、`pack.sh`） | [vendor 仓 · `tools/`](https://github.com/Skilemon/android_vendor_kyocera_msm8926/tree/cm-14.1/tools) |

理由很简单：这些东西的修改节奏跟 recovery 和 blob 清单一致，跟设备树不一致。
放在一起时，改一个 `mkhybrid.py` 的参数会出现在设备树的提交历史里。

**进这个目录的条件**：别人 clone 下来，不依赖某台具体机器的备份、某个特定网络、
某个操作系统，照文档就能跑。凡是「因为我是这么干活的」而存在的脚本，一律留在本地。

## device/ — 真机操作

| 脚本 | 干什么 |
|---|---|
| `serial_probe.py` | DL 模式（SBL1）串口握手 + 只读探测 |
| `serial_dump.py` | DL 模式按 GPT 备份分区（整机备份就是它做的） |
| `serial_write.py` | DL 模式写 GPT 条目区（已实测可行） |
| `serial_restore.py` | DL 模式按分区刷回备份（刷坏了从这儿回滚） |
| `flash_partition.py` | DL 通道直接写指定 eMMC 分区 |
| `flash_system.py` | 编排：备份 → 写 system → 清 data |
| `wipe_data.sh` | TWRP 里格式化 /data（关掉 3.4 内核不认的 fs 特性） |
| `setbcb.sh` | 系统内写 misc 的 `boot-recovery`（进 recovery 的兜底手段） |
| `check_dump.py` | 分区 dump 体检（离线，不连设备；查 magic、尺寸、全 0） |

## 为什么这些留在设备仓

它们描述的是**这台机器怎么对话**，与 Android 版本无关：7.1 和 10 都要备份、
都要在写坏时回滚、都要靠 DL 模式救命。`serial_restore.py` 在 17.1 上一样能用，
因为 DL 模式是 SBL1 提供的，那时候内核还没起来。

`wipe_data.sh` 和 `setbcb.sh` 看起来属于 recovery，但它们做的是"绕过 Android
直接动分区"，跟 `serial_*` 是同一类事，所以留在这里。

## 相关文档

- 刷机流程：[`docs/FLASHING.md`](../docs/FLASHING.md)
- 换系统（备份 → 写 system → 清 data）：[`docs/FLASH_SYSTEM.md`](../docs/FLASH_SYSTEM.md)
- 救砖（DL 模式）：[`docs/DEVICE_NOTES.md`](../docs/DEVICE_NOTES.md) 第 12 节
