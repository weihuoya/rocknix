# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2019-present Shanti Gilbert (https://github.com/shantigilbert)
# Copyright (C) 2023 JELOS (https://github.com/JustEnoughLinuxOS)

PKG_NAME="coreutils"
PKG_VERSION="9.4"
PKG_SHA256="ea613a4cf44612326e917201bbbcdfbd301de21ffc3b59b6e5c07e040b275e52"
PKG_LICENSE="GPLv2+"
PKG_SITE="https://www.gnu.org/software/coreutils/"
PKG_URL="https://ftp.gnu.org/gnu/coreutils/coreutils-${PKG_VERSION}.tar.xz"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="The GNU Core Utilities are the basic file, shell and text manipulation utilities of the GNU operating system."
PKG_TOOLCHAIN="auto"
PKG_CONFIGURE_OPTS_TARGET="--enable-install-program=arch"

makeinstall_target() {
  local bin
  mkdir -p ${INSTALL}/usr/bin ${INSTALL}/usr/sbin
  for bin in [ arch base32 base64 basename b2sum cat chgrp chmod chown chroot cksum comm cp csplit cut date dd df dirname du echo env expand expr factor false fmt fold groups head hostid id join link ln logname ls md5sum mkdir mkfifo mknod mktemp mv nice nl nohup nproc numfmt od paste pathchk pr printenv printf pwd readlink realpath rm rmdir seq sha1sum sha224sum sha256sum sha384sum sha512sum shred shuf sleep sort split stat stdbuf stty sum sync tac tail tee test timeout touch tr true truncate tsort tty uname unexpand uniq unlink uptime vdir wc whoami yes; do
    cp "${PKG_BUILD}/.${TARGET_NAME}/src/${bin}" "${INSTALL}/usr/bin/${bin}"
  done
  cp "${PKG_BUILD}/.${TARGET_NAME}/src/ginstall" ${INSTALL}/usr/bin/install
  ln -sf ../bin/chroot ${INSTALL}/usr/sbin/chroot
  mkdir -p ${INSTALL}/usr/lib/coreutils
  cp ${PKG_BUILD}/.${TARGET_NAME}/src/libstdbuf.so ${INSTALL}/usr/lib/coreutils/
}
