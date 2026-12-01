#!/usr/bin/env bash
#
# Bring up (or refresh) a LineageOS 14.1 checkout that has this device tree
# in it.
#
#   scripts/sync.sh                 first run, or a refresh
#   ROM=~/src/l14 scripts/sync.sh   somewhere else
#   scripts/sync.sh --no-sync       only re-link the device tree
#   scripts/sync.sh --pinned        use manifests/kyocera-pinned.xml, i.e. the
#                                   exact commits that were tested, instead of
#                                   whatever the cm-14.1 branch points at now
#   scripts/sync.sh --mirror        rewrite github.com and
#                                   android.googlesource.com to the mirrors that
#                                   are reachable from mainland China; see the
#                                   "网络" section of docs/BUILD.md
#
# The device tree is symlinked into the checkout rather than copied, so an
# edit here takes effect on the next `m` without re-running anything.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ROM=${ROM:-$HOME/android/lineage-14.1}
BRANCH=${BRANCH:-cm-14.1}
JOBS=${JOBS:-$(nproc)}
DO_SYNC=1
PINNED=0
MIRROR=0

for arg in "$@"; do
    case "$arg" in
        --no-sync) DO_SYNC=0 ;;
        --pinned)  PINNED=1 ;;
        --mirror)  MIRROR=1 ;;
        -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown argument: $arg" >&2; exit 2 ;;
    esac
done

say() { printf '\n== %s\n' "$*"; }

if [ "$MIRROR" -eq 1 ]; then
    say "mirrors"
    # git resolves insteadOf at the transport layer, so this also rewrites the
    # URLs repo builds from the manifest - repo itself never sees the change.
    # --global is the only scope that reaches every project repository, which
    # is why this leaves a mark outside this checkout:
    #   git config --global --remove-section url.https://v4.gh-proxy.org/https://github.com/
    #   git config --global --remove-section url.https://mirrors.ustc.edu.cn/aosp
    git config --global url."https://v4.gh-proxy.org/https://github.com/".insteadOf "https://github.com"
    git config --global url."https://mirrors.ustc.edu.cn/aosp".insteadOf "https://android.googlesource.com"
    git config --global --get-regexp 'url\..*insteadof' | sed 's/^/  /'
fi

say "checkout at $ROM"
mkdir -p "$ROM"
cd "$ROM"

if [ "$DO_SYNC" -eq 1 ]; then
    if [ ! -d .repo ]; then
        say "repo init ($BRANCH)"
        # --depth=1: the build reads a working tree, never history.  Without
        # it the first sync pulls several GB of commits nobody looks at.
        repo init --depth=1 -u https://github.com/LineageOS/android -b "$BRANCH"
    fi

    if [ "$PINNED" -eq 1 ]; then
        say "pinned manifest"
        # The pinned file already lists every project at a fixed commit,
        # including vendor/kyocera, so the local_manifests copy below would
        # be a duplicate path and repo refuses to start.
        test -f "$HERE/manifests/kyocera-pinned.xml" || {
            echo "manifests/kyocera-pinned.xml is missing - run scripts/pin.sh" >&2
            exit 1
        }
        cp "$HERE/manifests/kyocera-pinned.xml" .repo/manifests/kyocera-pinned.xml
        repo init -m kyocera-pinned.xml
    else
        say "local manifest"
        mkdir -p .repo/local_manifests
        cp "$HERE/manifests/kyocera.xml" .repo/local_manifests/kyocera.xml
        # Switching back from --pinned leaves that one behind, and then every
        # sync aborts on a duplicate path for vendor/kyocera.
        rm -f .repo/local_manifests/kyocera-pinned.xml
    fi

    say "repo sync -j$JOBS"
    # -c            current branch only
    # --force-sync  discard local changes in projects we do not own
    # --no-tags     nothing reads tags
    repo sync -c --force-sync --no-clone-bundle --no-tags --no-repo-verify -j"$JOBS"
fi

say "install the device tree"
# Not a symlink.  build/core/product_config.mk looks for products with
#
#   find device -path "*/$(CM_BUILD)/lineage.mk"
#
# and find does not descend into a symlinked directory, so `lunch
# lineage_kyl23` fails with "Can not locate config makefile for product"
# while the files are all there, one symlink away.  Copy instead; the source
# of truth stays this repository and the copy is refreshed on every run.
if [ -L device/kyocera ]; then
    rm -f device/kyocera
fi
# Replaced rather than merged: a file deleted in this repository has to
# disappear from the build tree too, and tar is the one thing every machine
# has.  Around 100 MB, under a second.
rm -rf device/kyocera
mkdir -p device/kyocera
( cd "$HERE" && tar --exclude=.git --exclude=./out -cf - . ) \
    | tar -C device/kyocera -xf -
test -f device/kyocera/msm8926-common/BoardConfigCommon.mk
test -f device/kyocera/kc01/BoardConfig.mk
test -f device/kyocera/kyl23/BoardConfig.mk
echo "  $(find device/kyocera -type f | wc -l) files in place"

say "tree size"
df -h "$ROM" | tail -1
