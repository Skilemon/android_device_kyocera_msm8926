#!/usr/bin/env bash
#
# One command, from a fresh clone to a flashable zip.
#
#   scripts/build.sh kc01                 sync + blobs + patch + build
#   scripts/build.sh both                 both products, one after the other
#   scripts/build.sh kyl23 --no-sync      reuse the checkout as it is
#   scripts/build.sh kc01 --skip-patches  for a tree you already patched
#   scripts/build.sh both --mirror        sync through the China mirrors
#
# The steps it runs, in order, and what each one is for:
#
#   sync.sh           repo init/sync + link this device tree into device/kyocera
#   fetch-blobs.sh    pull the proprietary binaries from a release asset
#   patch-blobs.sh    drop the one DT_NEEDED that bionic refuses to dlopen
#   patch-sources.sh  apply msm8926-common/patches/ to the synced tree
#   (this script)     lunch, pre-build the targets that fail in confusing
#                     ways when left to bacon, then mka bacon
#
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRIPTS="$HERE/scripts"
ROM=${ROM:-$HOME/android/lineage-14.1}
JOBS=${JOBS:-$(nproc)}

DEVICES=()
DO_SYNC=1
DO_PATCHES=1
MIRROR=0

usage() {
    sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'
    exit "${1:-0}"
}

while [ $# -gt 0 ]; do
    case "$1" in
        kc01|kyl23) DEVICES+=("$1") ;;
        both)       DEVICES=(kc01 kyl23) ;;
        --no-sync)  DO_SYNC=0 ;;
        --skip-patches) DO_PATCHES=0 ;;
        --mirror)   MIRROR=1 ;;
        --jobs)     JOBS=$2; shift ;;
        -h|--help)  usage 0 ;;
        *) echo "unknown argument: $1" >&2; usage 2 ;;
    esac
    shift
done

[ ${#DEVICES[@]} -eq 0 ] && { echo "pick a device: kc01, kyl23 or both" >&2; usage 2; }

say() { printf '\n\n=== %s\n' "$*"; }

export ROM

# ---------------------------------------------------------------- prepare ---
if [ "$DO_SYNC" -eq 1 ]; then
    say "sync"
    if [ "$MIRROR" -eq 1 ]; then
        "$SCRIPTS/sync.sh" --mirror
    else
        "$SCRIPTS/sync.sh"
    fi
else
    # Still refresh the copy under device/kyocera: an edit made here between
    # builds would otherwise never reach the tree being compiled.
    say "device tree"
    "$SCRIPTS/sync.sh" --no-sync
fi

[ -d "$ROM/.repo" ] || { echo "no checkout at $ROM; run without --no-sync first" >&2; exit 1; }

say "blobs"
"$SCRIPTS/fetch-blobs.sh"
"$SCRIPTS/patch-blobs.sh"

if [ "$DO_PATCHES" -eq 1 ]; then
    say "patches"
    "$SCRIPTS/patch-sources.sh"
fi

# ------------------------------------------------------------------ build ---
# Everything below has to run in one shell: envsetup.sh defines the functions
# `lunch` and `mka`, and they only exist in the shell that sourced it.
build_one() {
    local dev=$1

    say "build $dev"

    export CCACHE_DIR="${CCACHE_DIR:-$HOME/.ccache}"
    export USE_CCACHE=1
    export CCACHE_COMPRESS=1

    # jack 4.8 speaks TLSv1 only; jammy's openjdk-8 disables it.  See
    # scripts/deps.sh for the full story - repeated here so that a build on a
    # machine set up by hand still gets it.  Inside the container we are root
    # and there is no sudo, so only reach for it when the file is not writable.
    local sec=/usr/lib/jvm/java-8-openjdk-amd64/jre/lib/security/java.security
    if [ -f "$sec" ] && grep -q 'TLSv1\.1, ' "$sec"; then
        if [ -w "$sec" ]; then
            sed -i 's/TLSv1\.1, //; s/TLSv1, //' "$sec"
        else
            sudo sed -i 's/TLSv1\.1, //; s/TLSv1, //' "$sec"
        fi
    fi

    cd "$ROM"

    # envsetup.sh is not set -u clean, and neither is anything it defines:
    # gettop reads $TOP without a default, get_build_var reads
    # $BUILD_VAR_CACHE_READY, and both are called long after lunch returns.
    # -u stays off for the rest of the build; -e and pipefail still apply.
    set +u
    # vendor/cm/vendorsetup.sh opens with an un-timeout'd
    #   curl -s https://raw.githubusercontent.com/LineageOS/hudson/...
    # to seed the lunch menu with the devices Lineage builds nightly.  On a
    # network where that host does not answer, `source build/envsetup.sh`
    # blocks forever before printing a line.  Pointing https_proxy at a closed
    # port makes the call fail in milliseconds; nothing else in the build uses
    # that variable, and the empty result only means the menu skips the
    # official-device section.
    local saved_proxy=${https_proxy:-}
    export https_proxy=http://127.0.0.1:9
    # shellcheck disable=SC1091
    source build/envsetup.sh
    https_proxy=$saved_proxy
    [ -n "$saved_proxy" ] || unset https_proxy
    lunch "lineage_${dev}-userdebug"

    # cm-14.1 wart: org.cyanogenmod.platform.internal is built with javac and
    # puts the aapt output of platform-res on its source list, but nothing
    # orders the two.  Build the resources first; it is pure aapt, takes
    # seconds, and bacon then finds the files already there.
    mka org.cyanogenmod.platform-res -j"$JOBS"

    # The display HAL is where a 7.1 userspace meets the kernel headers in
    # prebuilt/kernel-headers.tar.gz, so an ABI mismatch shows up here first.
    # Names must be exact: ninja rejects the whole invocation on one unknown
    # target, and display-caf names these after $(TARGET_BOARD_PLATFORM).
    local platform
    platform=$(get_build_var TARGET_BOARD_PLATFORM)
    mka libqdutils libqdMetaData liboverlay libqservice libmemalloc \
        "hwcomposer.${platform}" "gralloc.${platform}" \
        "copybit.${platform}" -j"$JOBS"

    # wpa_supplicant is a 7.1 build on purpose - the 4.4 blob is what caused
    # every Wi-Fi bug on this device.  Build it early so a missing module
    # fails in minutes instead of at 90% of a two-hour build.
    mka wpa_supplicant -j"$JOBS"
    local wp="out/target/product/$dev/system/bin/wpa_supplicant"
    ls -l "$wp"
    # Not `strings | grep -q`: grep exits at the first match, strings then dies
    # of SIGPIPE, and with pipefail set the pipeline reports failure *because*
    # it matched.  Read the version once and match on the string.
    local ver
    ver=$(strings -a "$wp" | grep -m1 "wpa_supplicant v" || true)
    echo "$ver"
    case "$ver" in
        *v2.6-devel*) ;;
        *)
            echo "built supplicant is not the 7.1 one ($wp)" >&2
            return 1
            ;;
    esac

    mka bacon -j"$JOBS"
    ls -l "out/target/product/$dev/"*.zip
}

for dev in "${DEVICES[@]}"; do
    build_one "$dev"
done

say "done"
for dev in "${DEVICES[@]}"; do
    ls -lh "$ROM/out/target/product/$dev/"*.zip
done
