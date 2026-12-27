#!/bin/sh
set -eu

ROOT=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)
SLIM_BIN="${ROOT}/pkg-slim"

TMP=$(mktemp -d "${TMPDIR:-/tmp}/pkg-slim-unit.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

export PKG_SLIM_DIR="${TMP}/usr/local/etc/pkg/daemonless-slim.d"
export PKG_SLIM_AVAIL_DIR="${TMP}/usr/local/etc/pkg/daemonless-slim.available"
export PKG_SLIM_INFO_DIR="${TMP}/usr/local/share/info"
export PKG_SLIM_PKG_BIN="${TMP}/bin/pkg"

mkdir -p "${TMP}/bin" "${PKG_SLIM_AVAIL_DIR}"
cp "${ROOT}/conf/10-docs.conf" "${ROOT}/conf/20-dev.conf" "${ROOT}/conf/30-toolchain.conf" \
    "${PKG_SLIM_AVAIL_DIR}/"

cat > "${PKG_SLIM_PKG_BIN}" << 'EOF'
#!/bin/sh
set -eu
if [ "${MOCK_PKG_FAIL:-0}" = "1" ]; then
    echo "pkg: mock failure" >&2
    exit 1
fi
[ "${1:-}" = "config" ] && [ "${2:-}" = "FILES_IGNORE_GLOB" ] || exit 1
if [ "${MOCK_PKG_EMPTY:-0}" = "1" ]; then
    exit 0
fi
[ -d "${PKG_SLIM_DIR}" ] || exit 0
for f in "${PKG_SLIM_DIR}"/*.conf; do
    [ -e "$f" ] || continue
    awk -F'"' '/^[[:space:]]*"/ { print $2 }' "$f"
done
EOF
chmod +x "${PKG_SLIM_PKG_BIN}"

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

assert_contains() {
    haystack="$1"
    needle="$2"
    case "$haystack" in
        *"$needle"*) ;;
        *) fail "expected '$needle' in output:
$haystack" ;;
    esac
}

assert_not_contains() {
    haystack="$1"
    needle="$2"
    case "$haystack" in
        *"$needle"*) fail "unexpected '$needle' in output:
$haystack" ;;
    esac
}

echo "=== Unit 1: initial disabled status ==="
out=$(sh "${SLIM_BIN}" status)
assert_contains "$out" "status: disabled"
assert_contains "$out" "patterns: 0"
[ ! -d "${PKG_SLIM_INFO_DIR}" ] || fail "info dir should not exist yet"

echo "=== Unit 2: enable defaults all three tiers and creates info dir ==="
sh "${SLIM_BIN}" enable
[ -L "${PKG_SLIM_DIR}/10-docs.conf" ] || fail "missing 10-docs.conf symlink"
[ -L "${PKG_SLIM_DIR}/20-dev.conf" ] || fail "missing 20-dev.conf symlink"
[ -L "${PKG_SLIM_DIR}/30-toolchain.conf" ] || fail "missing 30-toolchain.conf symlink"
[ -d "${PKG_SLIM_INFO_DIR}" ] || fail "info dir not created"
out=$(sh "${SLIM_BIN}" status)
assert_contains "$out" "status: enabled (10-docs.conf, 20-dev.conf, 30-toolchain.conf)"
assert_contains "$out" "  /usr/share/man/*"
assert_contains "$out" "  /usr/share/openssl/man/*"
assert_contains "$out" "  /usr/local/share/doc/*"
assert_contains "$out" "  /usr/local/lib/*.a"
assert_contains "$out" "  /usr/local/lib/python3.[0-9]/test/*"
assert_contains "$out" "  /usr/local/lib/python3.[0-9][0-9]/test/*"
assert_contains "$out" "  /usr/local/share/gir-1.0/*"
assert_contains "$out" "  /usr/local/openjdk*/jmods/*"
assert_contains "$out" "  /usr/local/llvm*/bin/*"
assert_contains "$out" "  /usr/local/lib/gcc*/libgccjit*"
assert_contains "$out" "  /usr/local/lib/libopcodes*"
assert_contains "$out" "  /usr/local/lib/libctf*"
assert_contains "$out" "  /usr/local/lib/libsframe*"
assert_contains "$out" "  /usr/local/lib/bfd-plugins/*"

echo "=== Unit 3: enable docs toolchain removes 20-dev.conf ==="
sh "${SLIM_BIN}" enable docs toolchain
[ -L "${PKG_SLIM_DIR}/10-docs.conf" ] || fail "missing 10-docs.conf"
[ ! -e "${PKG_SLIM_DIR}/20-dev.conf" ] || fail "20-dev.conf should be removed"
[ -L "${PKG_SLIM_DIR}/30-toolchain.conf" ] || fail "missing 30-toolchain.conf"

echo "=== Unit 4: enable with --ignore-dir and --ignore flags ==="
sh "${SLIM_BIN}" enable --ignore-dir /usr/local/share/chromium/locales/ \
    --ignore='/usr/local/llvm*/lib/LLVMPolly.so' \
    --ignore-dir=/usr/local/share/zsh/// \
    --ignore '/usr/local/bin/cpp[0-9]*'
[ -f "${PKG_SLIM_DIR}/90-local.conf" ] || fail "90-local.conf missing"
out=$(sh "${SLIM_BIN}" status)
assert_contains "$out" "10-docs.conf, 20-dev.conf, 30-toolchain.conf, 90-local.conf"
assert_contains "$out" "  /usr/local/share/chromium/locales/*"
assert_contains "$out" "  /usr/local/llvm*/lib/LLVMPolly.so"
assert_contains "$out" "  /usr/local/share/zsh/*"
assert_contains "$out" "  /usr/local/bin/cpp[0-9]*"

echo "=== Unit 5: ignore-dir and ignore append and deduplicate ==="
sh "${SLIM_BIN}" ignore-dir /usr/local/share/zsh /usr/local/share/mime/
sh "${SLIM_BIN}" ignore '/usr/local/bin/cpp[0-9]*' '/usr/local/bin/cpp*' '/usr/local/lib/foo.a'
head -n 1 "${PKG_SLIM_DIR}/90-local.conf" | grep -Fq "# Managed by pkg-slim" || fail "missing managed header"
zsh_count=$(grep -c '/usr/local/share/zsh/\*' "${PKG_SLIM_DIR}/90-local.conf")
[ "$zsh_count" -eq 1 ] || fail "expected 1 zsh entry, got $zsh_count"
cpp_glob_count=$(grep -Fc '/usr/local/bin/cpp[0-9]*' "${PKG_SLIM_DIR}/90-local.conf")
[ "$cpp_glob_count" -eq 1 ] || fail "expected 1 cpp[0-9]* entry, got $cpp_glob_count"
grep -Fq '"/usr/local/bin/cpp*",' "${PKG_SLIM_DIR}/90-local.conf" || fail "missing /usr/local/bin/cpp*"
grep -Fq '"/usr/local/share/mime/*",' "${PKG_SLIM_DIR}/90-local.conf" || fail "missing /usr/local/share/mime/*"
grep -Fq '"/usr/local/lib/foo.a",' "${PKG_SLIM_DIR}/90-local.conf" || fail "missing /usr/local/lib/foo.a"

assert_fails() {
    if "$@" >/dev/null 2>&1; then
        fail "expected failure for: $*"
    fi
}

echo "=== Unit 6: invalid inputs fail non-zero without touching 90-local.conf ==="
before_sum=$(cksum "${PKG_SLIM_DIR}/90-local.conf")
tab_char=$(printf '\t')
cr_char=$(printf '\r')
assert_fails sh "${SLIM_BIN}" ignore-dir /
assert_fails sh "${SLIM_BIN}" ignore-dir ///
assert_fails sh "${SLIM_BIN}" ignore-dir /usr
assert_fails sh "${SLIM_BIN}" ignore-dir /usr/local
assert_fails sh "${SLIM_BIN}" ignore-dir /usr/local/
assert_fails sh "${SLIM_BIN}" ignore-dir '/usr/local/*'
assert_fails sh "${SLIM_BIN}" ignore-dir '/usr/local/?*'
assert_fails sh "${SLIM_BIN}" ignore-dir relative/path
assert_fails sh "${SLIM_BIN}" ignore-dir '/usr/local/bad"quote'
assert_fails sh "${SLIM_BIN}" ignore-dir '/usr/local/bad\slash'
assert_fails sh "${SLIM_BIN}" ignore /
assert_fails sh "${SLIM_BIN}" ignore '/*'
assert_fails sh "${SLIM_BIN}" ignore '/**'
assert_fails sh "${SLIM_BIN}" ignore '/*/*'
assert_fails sh "${SLIM_BIN}" ignore '/?*'
assert_fails sh "${SLIM_BIN}" ignore '//*'
assert_fails sh "${SLIM_BIN}" ignore /usr
assert_fails sh "${SLIM_BIN}" ignore '/usr/*'
assert_fails sh "${SLIM_BIN}" ignore /usr/local
assert_fails sh "${SLIM_BIN}" ignore '/usr/local/*'
assert_fails sh "${SLIM_BIN}" ignore '/usr/local/*/*'
assert_fails sh "${SLIM_BIN}" ignore '/usr/local/?*/foo'
assert_fails sh "${SLIM_BIN}" ignore '/usr/local/[a-z]/*'
assert_fails sh "${SLIM_BIN}" ignore '/usr/local/../*'
assert_fails sh "${SLIM_BIN}" ignore '/usr/local/share/../../*'
assert_fails sh "${SLIM_BIN}" ignore 'relative/*'
assert_fails sh "${SLIM_BIN}" ignore "/usr/local/share/${tab_char}foo/*"
assert_fails sh "${SLIM_BIN}" ignore "/usr/local/share/${cr_char}foo/*"
assert_fails sh "${SLIM_BIN}" ignore '/usr/local/share/${ABI}/*'
assert_fails sh "${SLIM_BIN}" ignore '/usr/local/bad"quote'
assert_fails sh "${SLIM_BIN}" ignore '/usr/local/bad\slash'
assert_fails sh "${SLIM_BIN}" enable bogus-tier
assert_fails sh "${SLIM_BIN}" enable --unknown-flag
assert_fails sh "${SLIM_BIN}" enable --ignore-dir
assert_fails sh "${SLIM_BIN}" enable --ignore
assert_fails sh "${SLIM_BIN}" ignore-dir
assert_fails sh "${SLIM_BIN}" ignore
assert_fails sh "${SLIM_BIN}" disable extra
assert_fails sh "${SLIM_BIN}" status extra
assert_fails sh "${SLIM_BIN}" unknowncmd
after_sum=$(cksum "${PKG_SLIM_DIR}/90-local.conf")
[ "$before_sum" = "$after_sum" ] || fail "90-local.conf modified on invalid input"

echo "=== Unit 7: enable docs preserves 90-local.conf and 50-custom.conf ==="
printf 'FILES_IGNORE_GLOB = [\n    "/usr/local/custom/*",\n];\n' > "${PKG_SLIM_DIR}/50-custom.conf"
sh "${SLIM_BIN}" enable docs
[ -L "${PKG_SLIM_DIR}/10-docs.conf" ] || fail "missing 10-docs.conf"
[ ! -e "${PKG_SLIM_DIR}/20-dev.conf" ] || fail "20-dev.conf should be removed"
[ ! -e "${PKG_SLIM_DIR}/30-toolchain.conf" ] || fail "30-toolchain.conf should be removed"
[ -f "${PKG_SLIM_DIR}/90-local.conf" ] || fail "90-local.conf should be preserved"
[ -f "${PKG_SLIM_DIR}/50-custom.conf" ] || fail "50-custom.conf should be preserved"

echo "=== Unit 8: disable removes all *.conf files ==="
sh "${SLIM_BIN}" disable
for f in "${PKG_SLIM_DIR}"/*.conf; do
    [ ! -e "$f" ] || fail "file left after disable: $f"
done
out=$(sh "${SLIM_BIN}" status)
assert_contains "$out" "status: disabled"
assert_contains "$out" "patterns: 0"

echo "=== Unit 9: status fails closed when pkg fails ==="
if MOCK_PKG_FAIL=1 sh "${SLIM_BIN}" status >/dev/null 2>&1; then
    fail "status should fail when pkg fails"
fi

echo "=== Unit 10: make install staging matches pkg/plist ==="
make -C "${ROOT}" install DESTDIR="${TMP}/stage" >/dev/null
STG="${TMP}/stage/usr/local"
[ -x "${STG}/bin/pkg-slim" ] || fail "installed pkg-slim missing or not executable"
[ ! -e "${STG}/etc/pkg.conf" ] || fail "staging should not write etc/pkg.conf directly"
plist_files="${TMP}/plist-files.txt"
staged_files="${TMP}/staged-files.txt"
: > "${plist_files}"
while IFS= read -r entry; do
    case "$entry" in
        @dir\ *)
            dir="${entry#@dir }"
            [ -d "${STG}/${dir}" ] || fail "plist @dir missing: ${dir}"
            ;;
        @*|"") ;;
        *)
            [ -f "${STG}/${entry}" ] || fail "plist file missing from stage: ${entry}"
            printf '%s\n' "${entry}" >> "${plist_files}"
            ;;
    esac
done < "${ROOT}/pkg/plist"
(cd "${STG}" && find . -type f | sed 's|^\./||' | sort) > "${staged_files}"
sort "${plist_files}" > "${plist_files}.sorted"
cmp -s "${plist_files}.sorted" "${staged_files}" || fail "staged files do not match pkg/plist"
for f in "${STG}/etc/pkg/daemonless-slim.d"/*.conf; do
    [ ! -e "$f" ] || fail "daemonless-slim.d should start empty, found $f"
done

echo "=== Unit 11: status fails when drop-ins exist but pkg reports 0 patterns ==="
sh "${SLIM_BIN}" enable docs
if MOCK_PKG_EMPTY=1 sh "${SLIM_BIN}" status >/dev/null 2>&1; then
    fail "status should fail when drop-ins are present but pkg returns 0 patterns"
fi
sh "${SLIM_BIN}" disable

echo "=== Unit 12: ignore refuses to overwrite unmanaged 90-local.conf ==="
printf 'FILES_IGNORE_REGEX = ["foo"];\n' > "${PKG_SLIM_DIR}/90-local.conf"
unmanaged_sum=$(cksum "${PKG_SLIM_DIR}/90-local.conf")
assert_fails sh "${SLIM_BIN}" ignore '/usr/local/share/zsh/*'
[ "$(cksum "${PKG_SLIM_DIR}/90-local.conf")" = "$unmanaged_sum" ] || fail "unmanaged 90-local.conf modified"

printf 'FILES_IGNORE_GLOB = ["/usr/local/lib/a"];\n' > "${PKG_SLIM_DIR}/90-local.conf"
inline_sum=$(cksum "${PKG_SLIM_DIR}/90-local.conf")
assert_fails sh "${SLIM_BIN}" ignore '/usr/local/share/zsh/*'
[ "$(cksum "${PKG_SLIM_DIR}/90-local.conf")" = "$inline_sum" ] || fail "inline 90-local.conf modified"

: > "${PKG_SLIM_DIR}/90-local.conf"
sh "${SLIM_BIN}" ignore '/usr/local/share/zsh/*'
head -n 1 "${PKG_SLIM_DIR}/90-local.conf" | grep -Fq "# Managed by pkg-slim" || fail "missing managed header after zero-byte 90-local.conf"
grep -Fq '"/usr/local/share/zsh/*",' "${PKG_SLIM_DIR}/90-local.conf" || fail "missing zsh glob after zero-byte 90-local.conf"

echo "=== Unit 13: bare freebsd-runtime PATH (no dirname, basename, or awk) ==="
BARE_BIN="${TMP}/bare-bin"
mkdir -p "${BARE_BIN}"
for tool in sh mkdir rm mv ln tr chmod; do
    tool_path=$(command -v "$tool")
    ln -sf "$tool_path" "${BARE_BIN}/${tool}"
done
cat > "${BARE_BIN}/pkg" << 'EOF'
#!/bin/sh
[ "${1:-}" = "config" ] && [ "${2:-}" = "FILES_IGNORE_GLOB" ] || exit 1
printf '/usr/share/man/*\n/usr/share/openssl/man/*\n/usr/local/share/doc/*\n'
EOF
chmod +x "${BARE_BIN}/pkg"
PATH="${BARE_BIN}" PKG_SLIM_PKG_BIN="${BARE_BIN}/pkg" "${BARE_BIN}/sh" "${SLIM_BIN}" enable docs
bare_out=$(PATH="${BARE_BIN}" PKG_SLIM_PKG_BIN="${BARE_BIN}/pkg" "${BARE_BIN}/sh" "${SLIM_BIN}" status)
assert_contains "$bare_out" "status: enabled (10-docs.conf, 90-local.conf)"
assert_contains "$bare_out" "patterns: 3"
PATH="${BARE_BIN}" PKG_SLIM_PKG_BIN="${BARE_BIN}/pkg" "${BARE_BIN}/sh" "${SLIM_BIN}" disable

echo "=== Unit 14: 20-dev.conf Python globs strip stdlib only, not site-packages/*/test ==="
matches_dev_glob() {
    target="$1"
    while IFS= read -r pat; do
        [ -n "$pat" ] || continue
        # sh case matches fnmatch(3) without FNM_PATHNAME (same as pkg FILES_IGNORE_GLOB)
        # shellcheck disable=SC2254
        case "$target" in
            $pat) return 0 ;;
        esac
    done <<EOF
$(awk -F'"' '/^[[:space:]]*"/ { print $2 }' "${ROOT}/conf/20-dev.conf")
EOF
    return 1
}
for p in \
    /usr/local/lib/python3.9/test/test_os.py \
    /usr/local/lib/python3.12/test/test_os.py \
    /usr/local/lib/python3.12/idlelib/idle.py \
    /usr/local/lib/python3.12/turtledemo/clock.py
do
    matches_dev_glob "$p" || fail "expected 20-dev.conf to strip stdlib path: $p"
done
for p in \
    /usr/local/lib/python3.12/site-packages/django/test/__init__.py \
    /usr/local/lib/python3.12/site-packages/django/test/client.py \
    /usr/local/lib/python3.12/site-packages/wagtail/test/utils.py
do
    if matches_dev_glob "$p"; then
        fail "20-dev.conf must not match site-packages path: $p"
    fi
done

echo "ALL 14 UNIT TESTS PASSED"
