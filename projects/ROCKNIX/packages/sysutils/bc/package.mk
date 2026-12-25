# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026-present ROCKNIX (https://github.com/ROCKNIX)

PKG_NAME="bc"
PKG_VERSION="1.08.2"
PKG_SHA256="ae470fec429775653e042015edc928d07c8c3b2fc59765172a330d3d87785f86"
PKG_LICENSE="GPL-3.0-or-later"
PKG_SITE="http://www.gnu.org/software/bc/"
PKG_URL="https://ftp.gnu.org/gnu/bc/${PKG_NAME}-${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="GNU bc arbitrary precision calculator language, replacing the BusyBox bc applet."
PKG_TOOLCHAIN="autotools"

PKG_CONFIGURE_OPTS_TARGET="--disable-nls --without-readline"

make_target() {
  make -C ${PKG_BUILD}/.${TARGET_NAME} SUBDIRS="lib bc"
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/bin
  cp ${PKG_BUILD}/.${TARGET_NAME}/bc/bc ${INSTALL}/usr/bin/bc
}
