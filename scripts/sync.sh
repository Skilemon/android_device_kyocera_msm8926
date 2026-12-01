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

for arg in "$@"; do
    case "$arg" in
        --no-sync) DO_SYNC=0 ;;
        --pinned)  PINNED=1 ;;
        -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown argument: $arg" >&2; exit 2 ;;
    esac
done

say() { printf '\n== %s\n' "$*"; }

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

say "link the device tree"
# A real directory here means either a fresh checkout or someone copied it in.
# Either way it is replaced: the source of truth is this repository.
if [ -e device/kyocera ] && [ ! -L device/kyocera ]; then
    echo "  device/kyocera exists as a real directory, replacing with a symlink"
    rm -rf device/kyocera
fi
mkdir -p device
ln -sfn "$HERE" device/kyocera
ls -l device/kyocera
test -f device/kyocera/msm8926-common/BoardConfigCommon.mk
test -f device/kyocera/kc01/BoardConfig.mk
test -f device/kyocera/kyl23/BoardConfig.mk

say "tree size"
df -h "$ROM" | tail -1
