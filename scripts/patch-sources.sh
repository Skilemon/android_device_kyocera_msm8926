#!/usr/bin/env bash
#
# Apply the patches this device needs on top of a freshly synced 14.1 tree.
#
# They live in msm8926-common/patches/ rather than in a heredoc inside a CI
# step, so they are reviewable and reproducible.  Applied right after sync and
# under set -e: a patch that no longer matches fails here in seconds instead of
# leaving a compile error to be discovered forty minutes into the build.
#
# Idempotent: `patch --forward` skips a hunk that is already applied, and the
# script only fails when a patch is rejected.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ROM=${ROM:-$HOME/android/lineage-14.1}
PATCHES="$HERE/msm8926-common/patches"

say() { printf '\n== %s\n' "$*"; }

if [ ! -d "$PATCHES" ]; then
    echo "no patches directory at $PATCHES" >&2
    exit 1
fi

cd "$ROM"

n=0
for p in "$PATCHES"/*.patch; do
    [ -e "$p" ] || continue
    say "$(basename "$p")"
    if patch -p1 --forward --batch --dry-run < "$p" >/dev/null 2>&1; then
        patch -p1 --forward --batch < "$p"
    elif patch -p1 --forward --batch --dry-run -R < "$p" >/dev/null 2>&1; then
        echo "  already applied, skipping"
    else
        echo "  does not apply and is not already applied - the tree moved" >&2
        exit 1
    fi
    n=$((n + 1))
done

say "$n patch(es) processed"
