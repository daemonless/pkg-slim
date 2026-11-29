#!/bin/sh
set -eu

case "$0" in
    */*) SCRIPT_DIR="${0%/*}" ;;
    *) SCRIPT_DIR="." ;;
esac
ROOT=$(CDPATH='' cd -- "${SCRIPT_DIR}/.." && pwd)
DESTDIR="${1:-}"
PREFIX="${DESTDIR%/}/usr/local"

install -d \
    "${PREFIX}/bin" \
    "${PREFIX}/etc/pkg/daemonless-slim.available" \
    "${PREFIX}/etc/pkg/daemonless-slim.d" \
    "${PREFIX}/share/info" \
    "${PREFIX}/share/pkg-slim"
install -m 755 "${ROOT}/pkg-slim" "${PREFIX}/bin/pkg-slim"
install -m 644 \
    "${ROOT}/conf/10-docs.conf" \
    "${ROOT}/conf/20-dev.conf" \
    "${ROOT}/conf/30-toolchain.conf" \
    "${PREFIX}/etc/pkg/daemonless-slim.available/"
install -m 644 "${ROOT}/conf/pkg.conf" "${PREFIX}/share/pkg-slim/pkg.conf"
