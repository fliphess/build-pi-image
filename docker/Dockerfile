ARG BASE_IMAGE=debian
ARG BASE_TAG=trixie

FROM ${BASE_IMAGE}:${BASE_TAG}
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV DEBIAN_FRONTEND=noninteractive

ARG APT_PROXY
ARG RASPI_KERNEL_VERSION=rpi-6.17.y

# hadolint ignore=DL3008
RUN true \
 && if [[ -n "${APT_PROXY}" ]] ; then echo "Acquire::http::Proxy \"${APT_PROXY}\";" > /etc/apt/apt.conf.d/01proxy ; fi \
 && apt-get -y update \
 && apt-get -y install --no-install-recommends \
      arch-test=*                  \
      bc=*                         \
      binfmt-support=*             \
      bison=*                      \
      bmap-tools=*                 \
      ca-certificates=*            \
      coreutils=*                  \
      crossbuild-essential-arm64=* \
      crossbuild-essential-armhf=* \
      curl=*                       \
      debootstrap=*                \
      device-tree-compiler=*       \
      dosfstools=*                 \
      e2fsprogs=*                  \
      fatresize=*                  \
      fdisk=*                      \
      file=*                       \
      flex=*                       \
      g++=*                        \
      gcc=*                        \
      gettext-base=*               \
      git=*                        \
      gpg=*                        \
      grep=*                       \
      jq=*                         \
      kpartx=*                     \
      kmod=*                       \
      less=*                       \
      libarchive-tools=*           \
      libc6-dev=*                  \
      libcap2-bin=*                \
      libgmp3-dev=*                \
      libguestfs-tools=*           \
      libmpc-dev=*                 \
      libncurses-dev=*             \
      libssl-dev=*                 \
      make=*                       \
      moreutils=*                  \
      ncdu=*                       \
      parted=*                     \
      pigz=*                       \
      procps=*                     \
      psmisc=*                     \
      python3-git=*                \
      python3-ply=*                \
      qemu-user-static=*           \
      quilt=*                      \
      rsync=*                      \
      squashfs-tools=*             \
      unzip=*                      \
      udev=*                       \
      util-linux=*                 \
      vim=*                        \
      whois=*                      \
      wpasupplicant=*              \
      xxd=*                        \
      xz-utils=*                   \
      zerofree=*                   \
      zip=*                        \
      zstd=*                       \
 \
 && rm -rf /var/lib/apt/lists/* /etc/apt/apt.conf.d/01proxy \
 && git clone --branch "${RASPI_KERNEL_VERSION}" --single-branch --depth=1 https://github.com/raspberrypi/linux /usr/src/linux

COPY . /work/
COPY --chmod=0755 --chown=0:0 ./docker/build-image.sh ./docker/library.sh /usr/local/bin/
COPY --chmod=0644 --chown=0:0 ./docker/remove-comments.sed /etc/remove-comments.sed

## Install syft
RUN curl -sSfL https://raw.githubusercontent.com/anchore/syft/main/install.sh | sh -s -- -b /usr/local/bin

WORKDIR /work
VOLUME ["/build", "/work", "/deploy"]
