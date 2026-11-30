#!/usr/bin/env bash
#
# Install everything a 14.1 build needs on the host.  Idempotent: running it
# twice is a no-op, and apt is the thing that decides what is already there.
#
#   scripts/deps.sh            install
#   scripts/deps.sh --check    only report what is missing, change nothing
#
set -euo pipefail

CHECK=0
[ "${1:-}" = "--check" ] && CHECK=1

SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo"

say() { printf '\n== %s\n' "$*"; }

if [ -r /etc/os-release ]; then
    . /etc/os-release
    case "${ID:-}" in
        ubuntu|debian|linuxmint|pop) ;;
        *) echo "this script knows apt only; ${ID:-unknown} is not supported" >&2
           echo "install the equivalents by hand, see docs/BUILD.md" >&2
           exit 1 ;;
    esac
else
    echo "no /etc/os-release; refusing to guess the package manager" >&2
    exit 1
fi

# jack 4.8 (the java compiler 14.1 uses) only speaks TLSv1, and jammy's
# openjdk-8 lists TLSv1/TLSv1.1 as disabled.  Without this every connection to
# the jack server fails the handshake and the build dies at 11%:
#
#   Jack server failed to (re)start, try 'jack-diagnose'
#   SSL error when connecting to the Jack server
#   FAILED: [code=47] setup-jack-server
JDK_SEC=/usr/lib/jvm/java-8-openjdk-amd64/jre/lib/security/java.security

if [ "$CHECK" -eq 1 ]; then
    missing=0
    for p in python2 openjdk-8-jdk lzop libncurses5 libtinfo5 patchelf; do
        if ! dpkg -s "$p" >/dev/null 2>&1; then
            echo "missing: $p"
            missing=$((missing + 1))
        fi
    done
    [ -f "$JDK_SEC" ] && grep -q 'TLSv1\.1, ' "$JDK_SEC" && echo "missing: jack TLS patch"
    command -v repo >/dev/null || echo "missing: repo"
    [ "$missing" -eq 0 ] && echo "deps: all present"
    exit 0
fi

say "apt packages"
$SUDO apt-get update
# Everything below is needed by the 14.1 build itself, not by the device tree:
# soong wants go and bison, the kernel dtbtool wants flex, and the host tools
# are a 32/64 bit mix.
$SUDO apt-get install -y --no-install-recommends \
    automake lzop bison gperf build-essential \
    zlib1g-dev g++-multilib gcc-multilib lib32z1-dev lib32ncurses-dev \
    libxml2-utils bzip2 libbz2-dev squashfs-tools pngcrush schedtool \
    dpkg-dev liblz4-tool optipng libssl-dev pwgen libswitch-perl \
    policycoreutils libxml-simple-perl bc imagemagick binutils cpio \
    rsync zip unzip ccache git curl \
    python2 libncurses5 libtinfo5 patchelf

# Separate call: --no-install-recommends skips ca-certificates-java, and java
# then cannot open its own trust store.
say "JDK 8"
$SUDO apt-get install -y openjdk-8-jdk

say "jack TLS workaround"
if [ -f "$JDK_SEC" ]; then
    $SUDO sed -i 's/TLSv1\.1, //; s/TLSv1, //' "$JDK_SEC"
fi

say "python -> python2"
# 14.1 still has scripts invoked as plain `python`; on 22.04 that is python3.
# Only create the link if nothing else already answers to `python`.
if ! command -v python >/dev/null 2>&1; then
    $SUDO ln -sf /usr/bin/python2 /usr/local/bin/python
fi

say "repo"
if ! command -v repo >/dev/null 2>&1; then
    curl -sL https://storage.googleapis.com/git-repo-downloads/repo -o /tmp/repo
    $SUDO install -m 755 /tmp/repo /usr/local/bin/repo
fi

# repo aborts on a checkout whose colour settings it cannot read, and the
# commit it makes otherwise carries the wrong identity.
git config --global color.ui false
git config --global user.name  >/dev/null 2>&1 || \
    git config --global user.name  "Lineage Builder"
git config --global user.email >/dev/null 2>&1 || \
    git config --global user.email "builder@users.noreply.github.com"

say "versions"
python --version
python3 --version
repo --version | head -2
