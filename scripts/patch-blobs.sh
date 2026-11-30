#!/usr/bin/env bash
#
# Strip the one DT_NEEDED entry that makes the camera HAL unloadable.
#
# bionic has refused libraries carrying DF_TEXTREL since 5.0, and the refusal
# happens inside dlopen() of *any* library that needs them:
#
#   E HAL: dlopen failed: /system/vendor/lib/libmmcamera_faceproc.so:
#          has text relocations
#   E CameraService: Could not load camera HAL module: -22
#
# libmmcamera_faceproc.so is the only object in this blob set with the flag
# (readelf -d over all of them), and camera.msm8226.so imports no symbol that
# is unique to it - the intersection of its 275 undefined symbols with
# faceproc's exports is malloc/memcpy/sqrt and friends, i.e. libc.  Dropping
# the entry changes nothing the linker needs.
#
# Idempotent: an already-fixed blob is left alone.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ROM=${ROM:-$HOME/android/lineage-14.1}
HAL="$ROM/vendor/kyocera/msm8926-common/proprietary/vendor/lib/hw/camera.msm8226.so"

say() { printf '\n== %s\n' "$*"; }

if [ ! -f "$HAL" ]; then
    echo "no camera HAL at $HAL - run scripts/fetch-blobs.sh first" >&2
    exit 1
fi

command -v readelf >/dev/null || { echo "readelf not found (binutils)" >&2; exit 1; }

say "before"
readelf -d "$HAL" | grep -c NEEDED || true
readelf -d "$HAL" | grep libmmcamera_faceproc || echo "  no faceproc dependency (already clean)"

if readelf -d "$HAL" | grep -q libmmcamera_faceproc; then
    command -v patchelf >/dev/null || { echo "patchelf not found; run scripts/deps.sh" >&2; exit 1; }
    say "removing libmmcamera_faceproc.so from NEEDED"
    patchelf --remove-needed libmmcamera_faceproc.so "$HAL"
fi

say "verify"
if readelf -d "$HAL" | grep -q libmmcamera_faceproc; then
    echo "still present - patchelf did not take" >&2
    exit 1
fi
echo "  clean; $(readelf -d "$HAL" | grep -c NEEDED) NEEDED entries remain"
