# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026-present ROCKNIX (https://github.com/ROCKNIX)

PKG_NAME="findutils"
PKG_VERSION="4.11.0"
PKG_SHA256="bfd19cb06cc71f3352d567e90284d8cdac02ac89774bbeadf0b533b0c11432fd"
PKG_LICENSE="GPL-3.0-or-later"
PKG_SITE="http://www.gnu.org/software/findutils/"
PKG_URL="https://ftp.gnu.org/gnu/findutils/${PKG_NAME}-${PKG_VERSION}.tar.xz"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="GNU findutils provides find and xargs utilities for locating and acting on files."
PKG_TOOLCHAIN="autotools"

PKG_CONFIGURE_OPTS_TARGET="--disable-nls --without-selinux"

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/bin
  cp ${PKG_BUILD}/.${TARGET_NAME}/find/find ${INSTALL}/usr/bin/find
  cp ${PKG_BUILD}/.${TARGET_NAME}/xargs/xargs ${INSTALL}/usr/bin/xargs
}
