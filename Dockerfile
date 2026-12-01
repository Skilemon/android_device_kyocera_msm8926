# A build host with everything a 14.1 build needs, so that "it compiles on
# my machine" stops being a variable.
#
#   docker build -t kyocera-l14 .
#   docker run --rm -it -v "$PWD:/src" -v "$HOME/android:/out" kyocera-l14
#   # inside:  ./build.sh kyl23
#
# The scripts mount the checkout at $PWD and the rom elsewhere; nothing is
# baked into the image except the toolchain, so an edit to the tree needs no
# rebuild of the image.
#
# 22.04 rather than something newer: it is the last release that still ships
# python2, and the 14.1 tree still has python2 scripts invoked as `python`.
# The prebuilt clang also links against ncurses5, which 24.04 dropped.

FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV LANG=C.UTF-8
ENV JAVA_HOME=/usr/lib/jvm/java-8-openjdk-amd64

# deps.sh is the single list of what a host needs; using it here means the
# image and the bare-metal instructions cannot drift apart.
COPY scripts/deps.sh /tmp/deps.sh
RUN bash /tmp/deps.sh && rm -f /tmp/deps.sh

# The build writes tens of GB and expects a real filesystem underneath, so
# the tree is mounted rather than copied into the image.
WORKDIR /src

CMD ["bash"]
