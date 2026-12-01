#!/usr/bin/env bash
#
# ./build.sh - the entry point docs/BUILD.md tells people to run.
#
# The implementation is scripts/build.sh, next to the other five steps it
# drives.  This wrapper exists so that the command in the documentation is
# the one people actually type, and so the repository root has one obvious
# place to start from.  Arguments pass through untouched:
#
#   ./build.sh kc01
#   ./build.sh both --no-sync
#   ./build.sh --help
#
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
exec "$HERE/scripts/build.sh" "$@"
