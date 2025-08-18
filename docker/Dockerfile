ARG BASE_IMAGE=debian
ARG BASE_TAG=trixie
FROM ${BASE_IMAGE}:${BASE_TAG}
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV DEBIAN_FRONTEND=noninteractive

RUN true \
 && apt-get -y update \
 && apt-get -y install --no-install-recommends \
      arch-test=*        \
      bc=*               \
      binfmt-support=*   \
      bmap-tools=*       \
      ca-certificates=*  \
      coreutils=*        \
      curl=*             \
      debootstrap=*      \
      dosfstools=*       \
      e2fsprogs=*        \
      fdisk=*            \
      file=*             \
      gettext-base=*     \
      git=*              \
      gpg=*              \
      grep=*             \
      jq=*               \
      kmod=*             \
      less=*             \
      libarchive-tools=* \
      libcap2-bin=*      \
      moreutils=*        \
      parted=*           \
      pigz=*             \
      procps=*           \
      psmisc=*           \
      qemu-user-static=* \
      quilt=*            \
      rsync=*            \
      udev=*             \
      vim=*              \
      wpasupplicant=*    \
      whois=*            \
      xxd=*              \
      xz-utils=*         \
      zerofree=*         \
      zip=*              \
      zstd=*             \
 \
 && rm -rf /var/lib/apt/lists/*

COPY . /work/
COPY --chmod=0755 --chown=0:0 ./docker/build-image.sh ./docker/library.sh /usr/local/bin/
COPY --chmod=0644 --chown=0:0 ./docker/remove-comments.sed /etc/remove-comments.sed
COPY --chmod=0640 --chown=0:0 ./docker/raspberrypi.gpg /etc/raspberrypi.gpg

## Install syft
RUN curl -sSfL https://raw.githubusercontent.com/anchore/syft/main/install.sh | sh -s -- -b /usr/local/bin

WORKDIR /work
VOLUME ["/build", "/work", "/deploy"]
