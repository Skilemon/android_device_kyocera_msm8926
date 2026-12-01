#!/usr/bin/env bash
#
# Fetch the proprietary binaries into vendor/kyocera/msm8926-common/.
#
# They are a release asset, not repository contents: 74 MB of Kyocera and
# Qualcomm code that we have no right to redistribute inside a source repo.
# The manifest that lists them *is* in git, so what lands here is verifiable.
#
#   scripts/fetch-blobs.sh              download and unpack
#   scripts/fetch-blobs.sh --force      re-download even if already there
#   BLOBS_VERSION=v4 scripts/fetch-blobs.sh
#
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ROM=${ROM:-$HOME/android/lineage-14.1}
VERSION=${BLOBS_VERSION:-v3}
DEST="$ROM/vendor/kyocera/msm8926-common"
MANIFEST="$HERE/../android_vendor_kyocera_msm8926/msm8926-common/proprietary-files.txt"
FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

# The file list is the authority on how many files should be there.  The
# vendor tree is a sibling checkout in the usual layout; fall back to the
# copy repo sync put at $ROM/vendor/kyocera.
[ -f "$MANIFEST" ] || MANIFEST="$ROM/vendor/kyocera/msm8926-common/proprietary-files.txt"
if [ ! -f "$MANIFEST" ]; then
    echo "no proprietary-files.txt found; is the vendor repository synced?" >&2
    exit 1
fi
WANT=$(grep -vcE '^\s*(#|$)' "$MANIFEST")

say() { printf '\n== %s\n' "$*"; }

if [ "$FORCE" -eq 0 ] && [ -d "$DEST/proprietary" ]; then
    HAVE=$(find "$DEST/proprietary" -type f | wc -l)
    if [ "$HAVE" -eq "$WANT" ]; then
        say "$HAVE/$WANT files already present, nothing to do"
        exit 0
    fi
    say "$HAVE of $WANT files present, refetching"
fi

# The release lives on the device repository: it is the one people clone to
# build, and a release asset cannot be in git anyway.  GH_PROXY prefixes the
# URL for networks where github.com itself is slow - the asset is served from
# a different host than git, so the insteadOf rewrite in sync.sh does not
# reach it.
URL="${BLOBS_URL:-https://github.com/Skilemon/android_device_kyocera_msm8926/releases/download/blobs-$VERSION/proprietary-$VERSION.tar.gz}"
URL="${GH_PROXY:+$GH_PROXY/}$URL"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

say "download blobs-$VERSION"
# GitHub's CDN answers 504 now and then - one run lost four in a row - so
# retry until it lands rather than for a fixed count.
for attempt in 1 2 3 4 5 6 7 8; do
    if curl -fL --retry 5 --retry-all-errors --retry-delay 5 \
             --connect-timeout 30 "$URL" -o "$TMP/proprietary.tar.gz"; then
        break
    fi
    echo "  attempt $attempt failed, retrying" >&2
    sleep $((attempt * 10))
done
test -s "$TMP/proprietary.tar.gz"

say "verify checksum"
if curl -fsL --connect-timeout 20 "$URL.sha256" -o "$TMP/sum" 2>/dev/null; then
    ( cd "$TMP" && sed 's|$|  proprietary.tar.gz|' sum 2>/dev/null | sha256sum -c - ) \
        || { echo "checksum mismatch" >&2; exit 1; }
else
    echo "  no .sha256 published for blobs-$VERSION - checking the archive only"
    tar -tzf "$TMP/proprietary.tar.gz" >/dev/null
fi

say "unpack into $DEST"
mkdir -p "$DEST"
tar -xzf "$TMP/proprietary.tar.gz" -C "$DEST"

# Six files come out of the stock image unreadable by anyone but root, and acp
# runs as the build user:
#
#   acp: unable to open '.../proprietary/vendor/bin/akscd': Permission denied
#
# (akscd is mode 0000 in stock, kcjprop_daemon and lkspad 0700, ps_ro.dat and
# ps_rw.dat 0400, dhcpcd-run-hooks 0550.)  a+rX adds read for everyone and an
# exec bit only where one already exists, so akscd stays non-executable.
chmod -R a+rX,u+w "$DEST/proprietary"

HAVE=$(find "$DEST/proprietary" -type f | wc -l)
say "$HAVE files, manifest expects $WANT"
if [ "$HAVE" -ne "$WANT" ]; then
    echo "count mismatch - the manifest and the release asset disagree" >&2
    exit 1
fi
du -sh "$DEST/proprietary"
