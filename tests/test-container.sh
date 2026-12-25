#!/bin/sh
set -eu

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

echo "=== PHASE 1: Build and install pkg-slim package and verify opt-in default ==="
if pkg info -e pkg-slim; then
    pkg-slim disable
    rm -f /usr/local/etc/pkg.conf
    pkg delete -fy pkg-slim
fi
IFS= read -r expected_ver < /src/VERSION
pkg_file=$(sh /src/pkg/build.sh /tmp)
[ -f "$pkg_file" ] || fail "expected built package file: $pkg_file"
pkg add "$pkg_file"
rm -f "$pkg_file"
install -m 644 /usr/local/share/pkg-slim/pkg.conf /usr/local/etc/pkg.conf

pkg_info=$(pkg query '%n	%v	%L	%o	auto=%a' pkg-slim)
echo "$pkg_info"
[ "$pkg_info" = "$(printf 'pkg-slim\t%s\tBSD2CLAUSE\tdaemonless/pkg-slim\tauto=0' "$expected_ver")" ] || fail "unexpected pkg-slim metadata: $pkg_info"
pkg check -s pkg-slim
[ "$(pkg autoremove -n | tail -n 1)" = "Nothing to do." ] || fail "expected clean pkg autoremove -n"

status_out=$(pkg-slim status)
echo "$status_out"
case "$status_out" in
    *"status: disabled"*"patterns: 0"*) ;;
    *) fail "expected disabled status with 0 patterns" ;;
esac
[ "$(pkg config AUTOCLEAN)" = "yes" ] || fail "expected AUTOCLEAN=yes"
[ -z "$(pkg config FILES_IGNORE_GLOB)" ] || fail "expected empty FILES_IGNORE_GLOB by default"

if [ -n "${PKG_CACHE_URL:-}" ]; then
    sed -e "s|pkg+https://pkg.FreeBSD.org|http://${PKG_CACHE_URL}|g" \
        -e 's|mirror_type: "srv"|mirror_type: "none"|g' \
        /etc/pkg/FreeBSD.conf > /tmp/FreeBSD.conf.cache
    mv /tmp/FreeBSD.conf.cache /etc/pkg/FreeBSD.conf
fi

pkg update
pkg install -y tree
[ -f /usr/local/share/man/man1/tree.1.gz ] || fail "stock tree install should keep man page"

echo "=== PHASE 2: pkg-slim enable + postgresql18 + pgvector + ffmpeg + openblas ==="
pkg-slim enable --ignore-dir /usr/local/share/zsh
globs=$(pkg config FILES_IGNORE_GLOB)
for expected in \
    "/usr/share/man/*" \
    "/usr/share/openssl/man/*" \
    "/usr/local/share/man/*" \
    "/usr/local/include/*" \
    "/usr/local/llvm*/bin/*" \
    "/usr/local/libexec/gcc*/*" \
    "/usr/local/bin/ld.bfd" \
    "/usr/local/share/zsh/*"
do
    case "$globs" in
        *"$expected"*) ;;
        *) fail "missing expected glob: $expected" ;;
    esac
done

pkg install -y FreeBSD-bmake postgresql18-server postgresql18-client postgresql18-pgvector ffmpeg openblas
pkg install -f -y FreeBSD-dhclient FreeBSD-openssl
pkg check -s -a

echo "--- Measuring sizes after slim install (disk / apparent) ---"
du -sh /usr/local/llvm19 /usr/local/lib/gcc14 /usr/local
du -sh -A /usr/local/llvm19 /usr/local/lib/gcc14 /usr/local

echo "--- Verifying stripped files are absent ---"
for gone in \
    /usr/local/llvm19/bin \
    /usr/local/llvm19/include \
    /usr/local/libexec/gcc14 \
    /usr/local/lib/gcc14/include \
    /usr/local/bin/gcc14 \
    /usr/local/bin/g++14 \
    /usr/local/bin/gfortran14 \
    /usr/local/bin/ld.bfd \
    /usr/local/lib/libctf.so \
    /usr/local/lib/libsframe.so \
    /usr/local/lib/bfd-plugins \
    /usr/local/include/postgresql \
    /usr/local/include/libavcodec \
    /usr/local/share/doc/postgresql \
    /usr/share/man/man1/make.1.gz \
    /usr/share/man/man8/dhclient.8.gz \
    /usr/share/openssl/man/man1/CA.pl.1.gz
do
    [ ! -e "$gone" ] || fail "expected stripped path to be absent: $gone"
done

for d in /usr/local/x86_64-portbld-freebsd* /usr/local/lib/python*/test /usr/local/lib/python*/idlelib /usr/local/lib/python*/turtledemo; do
    [ ! -e "$d" ] || fail "expected stripped dir to be absent: $d"
done

a_left=$(find /usr/local/llvm19 /usr/local/lib/gcc14 -name '*.a' 2>/dev/null || true)
[ -z "$a_left" ] || fail "unexpected .a files left in toolchain dirs: $a_left"
[ ! -f /usr/local/lib/libbfd.a ] || fail "unexpected /usr/local/lib/libbfd.a"

echo "--- Running ELF ldd check across /usr/local ---"
ldd_errors=0
find /usr/local -type f | while IFS= read -r f; do
    case "$f" in
        /usr/local/lib32/*) continue ;;
    esac
    ftype=$(file -b "$f" 2>/dev/null || true)
    case "$ftype" in
        *"ELF "*"dynamically linked"*)
            if ! ldd_out=$(ldd "$f" 2>&1); then
                echo "LDD-ERROR ($f): $ldd_out" >&2
                touch /tmp/.ldd_failed
                continue
            fi
            case "$ldd_out" in
                *"not found"*)
                    echo "MISSING-SHLIB ($f):" >&2
                    echo "$ldd_out" >&2
                    touch /tmp/.ldd_failed
                    ;;
            esac
            ;;
    esac
done
if [ -f /tmp/.ldd_failed ]; then
    rm -f /tmp/.ldd_failed
    fail "ldd check found missing shared libraries under /usr/local"
fi
ldd /usr/local/lib/libopenblas.so
ldd /usr/local/lib/postgresql/llvmjit.so
echo "ldd check clean across all dynamically linked ELFs in /usr/local"

echo "--- Runtime smoke test: ffmpeg + openblas ---"
ffmpeg_v=$(ffmpeg -version)
printf '%s\n' "$ffmpeg_v" | head -n 2
ffmpeg -hide_banner -loglevel error -f lavfi -i testsrc=duration=1:size=160x120:rate=10 -f null -

echo "--- Runtime smoke test: PostgreSQL 18 + pgvector + LLVM JIT ---"
mkdir -p /tmp/pgdata /var/run/postgresql
chown -R bsd:bsd /tmp/pgdata /var/run/postgresql
dsu bsd /usr/local/bin/initdb -D /tmp/pgdata -U postgres --auth=trust >/dev/null
dsu bsd /usr/local/bin/pg_ctl -D /tmp/pgdata -l /tmp/pg.log -o "-k /var/run/postgresql -h ''" start
dsu bsd /usr/local/bin/psql -h /var/run/postgresql -U postgres -d postgres -c "CREATE EXTENSION vector; SELECT extversion FROM pg_extension WHERE extname = 'vector';"
jit_out=$(dsu bsd /usr/local/bin/psql -h /var/run/postgresql -U postgres -d postgres -XAtc "SET jit = on; SET jit_above_cost = 0; SET jit_inline_above_cost = 0; SET jit_optimize_above_cost = 0; EXPLAIN (ANALYZE, VERBOSE) SELECT sum(i * 2) FROM generate_series(1, 100000) AS i;")
echo "$jit_out"
case "$jit_out" in
    *"JIT:"*"Functions:"*) ;;
    *)
        dsu bsd /usr/local/bin/pg_ctl -D /tmp/pgdata stop -m immediate >/dev/null 2>&1 || true
        fail "expected PostgreSQL LLVM JIT output"
        ;;
esac
dsu bsd /usr/local/bin/pg_ctl -D /tmp/pgdata stop -m fast
rm -rf /tmp/pgdata /tmp/pg.log

echo "--- Durability test: pkg upgrade -f tree ---"
pkg upgrade -f -y tree
[ ! -f /usr/local/share/man/man1/tree.1.gz ] || fail "upgraded tree should strip man page"
tree --version
pkg check -s tree

echo "=== PHASE 3: pkg-slim disable restores stock installs ==="
pkg-slim disable
disable_out=$(pkg-slim status)
echo "$disable_out"
case "$disable_out" in
    *"status: disabled"*"patterns: 0"*) ;;
    *) fail "expected disabled status after disable" ;;
esac
[ -z "$(pkg config FILES_IGNORE_GLOB)" ] || fail "expected empty FILES_IGNORE_GLOB after disable"

pkg install -f -y tree FreeBSD-bmake FreeBSD-dhclient FreeBSD-openssl gcc14 llvm19
[ -f /usr/local/share/man/man1/tree.1.gz ] || fail "tree man page should return after disable"
[ -f /usr/share/man/man1/make.1.gz ] || fail "bmake man page should return after disable"
[ -f /usr/share/man/man8/dhclient.8.gz ] || fail "dhclient man page should return after disable"
[ -f /usr/share/openssl/man/man1/CA.pl.1.gz ] || fail "openssl man page should return after disable"
gcc_v=$(/usr/local/bin/gcc14 --version)
printf '%s\n' "$gcc_v" | head -n 1
clang_v=$(/usr/local/llvm19/bin/clang-19 --version)
printf '%s\n' "$clang_v" | head -n 2
/usr/local/bin/clang19 --version >/dev/null
[ -d /usr/local/llvm19/include ] || fail "llvm19 include dir missing after disable"
[ -n "$(ls -A /usr/local/llvm19/include)" ] || fail "llvm19 include dir empty after disable"
pkg check -s -a

echo "ALL CONTAINER TESTS PASSED"
