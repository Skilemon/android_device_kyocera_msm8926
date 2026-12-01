#!/usr/bin/env bash
#
# Freeze the tree you just synced into manifests/kyocera-pinned.xml.
#
#   scripts/pin.sh                  write the manifest, then print a summary
#   ROM=~/src/l14 scripts/pin.sh    for a checkout that is not the default
#
# Why this exists: `repo init -b cm-14.1` tracks a branch, so a clone made six
# months from now syncs whatever cm-14.1 points at then - different sources,
# different build, and no way to tell why the zip came out different from the
# one that was tested.  `repo manifest -r` writes every project at the commit
# it is actually checked out at, which turns the tree into a thing that can be
# rebuilt exactly.
#
# The file is meant to be committed.  Once it is, sync.sh --pinned uses it.
#
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ROM=${ROM:-$HOME/android/lineage-14.1}
OUT="$HERE/manifests/kyocera-pinned.xml"

if [ ! -d "$ROM/.repo" ]; then
    echo "no .repo under $ROM - sync first (scripts/sync.sh), then pin" >&2
    exit 1
fi

cd "$ROM"

# -r  revisions as commit ids, not branch names
# -o  write here instead of stdout
echo "== pinning $ROM"
repo manifest -r -o "$OUT"

python3 - "$OUT" <<'PY'
import sys, re, xml.etree.ElementTree as ET

path = sys.argv[1]
root = ET.parse(path).getroot()
projects = root.findall("project")
if not projects:
    sys.exit("pinned manifest has no <project> entries")

bad = []
for p in projects:
    rev = p.get("revision", "")
    # A branch name here means repo could not resolve it to a commit, which
    # would leave the file just as floating as the manifest it replaces.
    if not re.fullmatch(r"[0-9a-f]{40}", rev):
        bad.append("%s -> %r" % (p.get("name"), rev))

print("projects: %d" % len(projects))
print("path:     %s" % path)
if bad:
    print("\n! %d project(s) are not pinned to a commit:" % len(bad))
    for b in bad[:10]:
        print("   " + b)
    sys.exit(1)
print("all projects pinned to a 40-character commit id")
PY

echo
echo "next: review the diff, commit it, and build with"
echo "      scripts/sync.sh --pinned"
