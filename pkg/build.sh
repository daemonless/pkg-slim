#!/bin/sh
set -eu

case "$0" in
    */*) SCRIPT_DIR="${0%/*}" ;;
    *) SCRIPT_DIR="." ;;
esac
ROOT=$(CDPATH='' cd -- "${SCRIPT_DIR}/.." && pwd)
OUTDIR="${1:-.}"

IFS= read -r VERSION < "${ROOT}/VERSION" || [ -n "${VERSION:-}" ]
if [ -z "${VERSION:-}" ]; then
    echo "pkg/build.sh: empty VERSION file" >&2
    exit 1
fi
case "${VERSION}" in
    *[!0-9A-Za-z._+,]*)
        echo "pkg/build.sh: invalid version: ${VERSION}" >&2
        exit 1
        ;;
esac

# A tagged checkout must agree with VERSION (skipped without git, e.g. a tarball).
TAG=$(git -C "${ROOT}" describe --tags --exact-match 2>/dev/null || true)
if [ -n "${TAG}" ] && [ "${TAG#v}" != "${VERSION}" ]; then
    echo "pkg/build.sh: tag ${TAG} does not match VERSION ${VERSION}" >&2
    exit 1
fi

mkdir -p "${OUTDIR}"
OUTDIR=$(CDPATH='' cd -- "${OUTDIR}" && pwd)

STAGE=$(mktemp -d "${TMPDIR:-/tmp}/pkg-slim-build.XXXXXX")
trap 'rm -rf "${STAGE}"' EXIT

mkdir -p "${STAGE}/meta" "${STAGE}/root"
sh "${ROOT}/pkg/install.sh" "${STAGE}/root"

(cd "${STAGE}/root/usr/local" && find . -type f | sed 's|^\./||' | sort) > "${STAGE}/staged.txt"
grep -v '^@' "${ROOT}/pkg/plist" | grep -v '^$' | sort > "${STAGE}/plist.txt"
if [ "$(/sbin/sha256 -q "${STAGE}/staged.txt")" != "$(/sbin/sha256 -q "${STAGE}/plist.txt")" ]; then
    echo "pkg/build.sh: staged files do not match pkg/plist" >&2
    exit 1
fi

sed "s|%%VERSION%%|${VERSION}|g" "${ROOT}/pkg/+MANIFEST.in" > "${STAGE}/meta/+MANIFEST"

pkg create -m "${STAGE}/meta" -p "${ROOT}/pkg/plist" -r "${STAGE}/root" -o "${OUTDIR}"
echo "${OUTDIR}/pkg-slim-${VERSION}.pkg"
