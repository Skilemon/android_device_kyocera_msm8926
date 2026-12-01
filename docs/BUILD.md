# 构建

从零到 `lineage-14.1-<日期>-UNOFFICIAL-<device>.zip`，三条命令。

```bash
git clone https://github.com/Skilemon/android_device_kyocera_msm8926.git
cd android_device_kyocera_msm8926

./scripts/deps.sh          # 装依赖，一次就够
./build.sh both            # 同步 + blobs + 补丁 + 编译两台
```

`both` 会依次出 `kc01` 和 `kyl23` 两个包。只编一台用 `./build.sh kyl23`。
根目录的 `build.sh` 只是转发到 `scripts/build.sh`，两个路径等价，参数原样传。

## 机器要求

| | 最低 | 建议 |
|---|---|---|
| 系统 | Ubuntu 22.04 | 同（jammy 是最后一个还带 python2 和 libncurses5 的 LTS） |
| 磁盘 | 120 GB | 200 GB SSD（源码 35 GB + out 60 GB + ccache 20 GB） |
| 内存 | 8 GB + 8 GB swap | 16 GB |
| 时间 | 首次 6 小时 | 有 ccache 后增量 20–40 分钟 |

Debian 12 也能跑，但 `libncurses5` 要自己从 oldstable 装。别的发行版没试过，
`deps.sh` 会在检测到非 apt 系统时直接退出，不会留一个半装状态。

## 网络

`repo sync` 要拉 593 个仓库，其中 176 个在 GitHub、303 个在
`android.googlesource.com`。后者在中国大陆不可达（TCP 连 SYN-SENT 就停住），
所以从国内直接 `./build.sh` 会卡在 sync 上；GitHub 那边不重写也能通，但慢得多。

一条开关：

```bash
./scripts/sync.sh --mirror          # 或 ./build.sh both --mirror
```

它做两件事，都是 git 层的 URL 重写，repo 自己不知道：

```
https://github.com/             → https://v4.gh-proxy.org/https://github.com/
https://android.googlesource.com → https://mirrors.ustc.edu.cn/aosp
```

为什么是这两个地址，实测数据（北京腾讯云出口，同一时段，3 并发各拉
`external/skia`、`frameworks/av`、`bionic` 三个仓）：

| 通道 | 速度 | 备注 |
|---|---|---|
| GitHub 直连 | 0（25 s 内没建成连接） | |
| gh-proxy.org → GitHub | 6.9 MB/s | 旧地址 |
| **v4.gh-proxy.org → GitHub** | **12.7 MB/s** | 现用 |
| android.googlesource.com | 不可达 | TCP 连 SYN-SENT 就停住 |
| 清华 tuna | 3.6 MB/s | |
| **中科大 ustc** | **10.5 MB/s** | 现用 |
| 北外 bfsu | 10.5 MB/s | 同样快，备用 |
| 阿里云 / 华为云 / 腾讯云 / 上交 / 南大 | 无 AOSP 镜像 | `ls-remote` 直接 404 |

ustc 和 bfsu 的 303 个项目都带 `android-7.1.2_r36`，覆盖完整。

两条都要，缺一条 sync 就会卡：AOSP 那 303 个项目的 revision 是 tag
`android-7.1.2_r36`（写在 `default.xml` 的 `<remote name="aosp">` 上，不是
`cm-14.1`），所以镜像必须有这个 tag，不能是别的分支。

重写是全局的（git 只在全局配置里才覆盖到每个 project 仓库），撤销：

```bash
git config --global --remove-section url.https://v4.gh-proxy.org/https://github.com/
git config --global --remove-section url.https://mirrors.ustc.edu.cn/aosp
```

在境外机器上不加 `--mirror` 就是直连，没必要绕。

## 每一步在做什么

| 脚本 | 作用 | 可单独跑 |
|---|---|---|
| `deps.sh` | apt 包、JDK 8、python2 链接、repo、jack 的 TLS 补丁 | `--check` 只报告缺什么 |
| `sync.sh` | `repo init/sync` cm-14.1 + 把本仓库链接到 `device/kyocera` | `--no-sync` 只重新链接 |
| `fetch-blobs.sh` | 从 Release 下 74 MB 二进制，校验、解压、修权限 | `--force` 重下 |
| `patch-blobs.sh` | `patchelf` 去掉相机 HAL 的 `libmmcamera_faceproc` 依赖 | 幂等 |
| `patch-sources.sh` | 给同步下来的源码打 `msm8926-common/patches/*.patch` | 幂等 |
| `pin.sh` | 把当前同步结果写成 `manifests/kyocera-pinned.xml`，每个项目钉到 commit | 见下一节 |
| `build.sh` | 上面四步 + `lunch` + `mka bacon` | 总入口 |

默认落盘位置 `$HOME/android/lineage-14.1`，用 `ROM=` 改：

```bash
ROM=/mnt/ssd/l14 ./scripts/build.sh kc01
```

## 为什么二进制不在仓库里

`vendor/kyocera/msm8926-common/proprietary/` 有 74 MB、568 个文件，是京瓷和高通的
版权物。放进 git 有两个问题：每个只想看设备树的人要多拉 74 MB；仓库会变成一个
我们无权做的再分发渠道。

所以清单（`proprietary-files.txt`，带每条的字节数）在
[`android_vendor_kyocera_msm8926`](https://github.com/Skilemon/android_vendor_kyocera_msm8926)
里，二进制在它的 Release 里。`fetch-blobs.sh` 下载后会核对文件数和清单是否一致。

想自己从设备提取而不是用我们的 Release，见 vendor 仓的 README。

## 构建顺序里的三个前置目标

`build.sh` 不是直接 `mka bacon`，中间插了三次编译。每一次都对应一个
"不这么干就会在 40 分钟后失败"的问题：

| 目标 | 不先编的后果 |
|---|---|
| `org.cyanogenmod.platform-res` | javac 找不到 aapt 生成的 `Manifest.java`，`FAILED: [code=41]`，在 34% |
| `hwcomposer/gralloc/copybit/lib*` | 显示 HAL 的 ABI 不匹配要到 37% 才暴露 |
| `wpa_supplicant` | 编出来如果是 4.4 的旧二进制，Wi-Fi 问题会以"能连但老掉线"的形式出现 |

第三个还带一个断言：产物里必须能找到 `v2.6-devel`。7.1 的 supplicant 是这个版本，
4.4 那个是 `v2.6-devel` 之前的构建，字符串不同。

## 只重编一部分

`sync.sh` 把本仓库 symlink 成 `device/kyocera`，所以改完 device 树不用重跑任何步骤：

```bash
cd $HOME/android/lineage-14.1
source build/envsetup.sh
lunch lineage_kc01-userdebug
mka bacon -j$(nproc)
```

改了 `msm8926-common/patches/` 里的补丁要重跑 `patch-sources.sh`（它幂等，
已打过会跳过），然后再编。

## 固定版本

`repo init -b cm-14.1` 跟的是分支。半年后 clone，同步到的是那时的 cm-14.1，
源码和这次测试的可能已经不是同一份。把版本钉住：

```bash
./scripts/sync.sh                 # 先同步到一棵确定的树
./scripts/pin.sh                  # 写 manifests/kyocera-pinned.xml
git add manifests/kyocera-pinned.xml && git commit
```

之后用 `./scripts/sync.sh --pinned` 同步，拿到的就是这份 XML 里每个项目的那
一个 commit。`pin.sh` 会逐项检查 revision 是不是 40 位 sha，只要有一项还是
分支名就报错退出——那种文件等于没钉。

`--pinned` 模式下不再叠加 `manifests/kyocera.xml`：pinned 文件已经把
`vendor/kyocera` 列进去了，两份 manifest 同时生效会让 repo 在 duplicate path
上报错。

## 容器

`Dockerfile` 是 `ubuntu:22.04` 加上 `deps.sh` 的全部依赖。构建时直接复用那份
脚本，所以容器和裸机的依赖列表不会各写一份：

```bash
docker build -t kyocera-l14 .
docker run --rm -it -v "$PWD:/src" -v "$HOME/android:/out" kyocera-l14
# 容器内
./build.sh kyl23
```

源码树和产物都在挂载卷上，改设备树不需要重建镜像。

## CI

`.github/workflows/lineage.yml` 走的还是原来的分步流程，没有改成调 `build.sh`。
两套逻辑同时存在是暂时的：P0 的目标是先证明本地脚本能出**同样的包**，等这一步
验收通过，CI 会改成三行 `./scripts/build.sh both`，避免两份逻辑漂移。

在那之前，如果改了构建参数，两边都要改。

## 常见问题

**`repo: command not found`** —— `deps.sh` 装完后重开一个 shell。

**`python: command not found`** —— 14.1 有脚本按 `python` 调 python2。
`deps.sh` 只在系统里没有 `python` 时才建链接；如果你的环境里 `python` 已经指向
python3，手动 `sudo ln -sf /usr/bin/python2 /usr/local/bin/python`。

**`SSL error when connecting to the Jack server`** —— JDK 8 的
`java.security` 里还禁着 TLSv1。`deps.sh` 和 `build.sh` 都会改，但如果你手动装过
JDK，检查 `grep -A3 disabledAlgorithms /usr/lib/jvm/java-8-openjdk-amd64/jre/lib/security/java.security`。

**`acp: unable to open ... akscd: Permission denied`** —— blobs 的权限没修。
`chmod -R a+rX,u+w vendor/kyocera/msm8926-common/proprietary`。

**编到 89% 报 `error in opening zip file`** —— WebView 的 Git LFS 指针没拉。
CI 里单独有一步，本地需要：

```bash
cd external/chromium-webview/prebuilt/arm
git lfs install --local && git lfs pull
```

**`device/kyocera` 是个目录不是链接** —— 有人在里面 `cp` 过东西。
`./scripts/sync.sh --no-sync` 会删掉并重建链接。
