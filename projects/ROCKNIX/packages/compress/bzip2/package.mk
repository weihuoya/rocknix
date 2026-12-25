# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026-present ROCKNIX (https://github.com/ROCKNIX)

. ${ROOT}/packages/compress/bzip2/package.mk

eval "core_$(declare -f post_make_target)"
post_make_target() {
  core_post_make_target
  make -C ${PKG_BUILD}/.${TARGET_NAME} CC="${CC}" CFLAGS="${CFLAGS}" bzip2
}

eval "core_$(declare -f makeinstall_target)"
makeinstall_target() {
  core_makeinstall_target
  mkdir -p ${INSTALL}/usr/bin
  cp ${PKG_BUILD}/.${TARGET_NAME}/bzip2 ${INSTALL}/usr/bin/bzip2
  ln -sf bzip2 ${INSTALL}/usr/bin/bunzip2
  ln -sf bzip2 ${INSTALL}/usr/bin/bzcat
}
