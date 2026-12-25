# pkg-slim

Opt-in `FILES_IGNORE_GLOB` profile manager for Daemonless FreeBSD containers.

The package installs its config template at `/usr/local/share/pkg-slim/pkg.conf` (setting `AUTOCLEAN = true;` and merging `/usr/local/etc/pkg/daemonless-slim.d/*.conf` via `duplicate=merge`) with `daemonless-slim.d/` empty; container base images install it to `/usr/local/etc/pkg.conf`.

## Tiers

Templates live in `/usr/local/etc/pkg/daemonless-slim.available/`:

- `10-docs.conf` (`docs`): base (`/usr/share/man`, `/usr/share/openssl/man`) and ports (`/usr/local/share/doc`, man pages, examples, info pages) documentation
- `20-dev.conf` (`dev`): `/usr/local/include`, `libdata/pkgconfig`, `*.a` static archives, Python stdlib `test/`, `idlelib/`, and `turtledemo/`, `gir-1.0`, and OpenJDK `jmods`/`src.zip`/`ct.sym`/`demo`/`include`
- `30-toolchain.conf` (`toolchain`): LLVM/Clang, GCC (`libgccjit*` included), and GNU binutils (`libopcodes*`/`libbfd*`/`libctf*`/`libsframe*`/`bfd-plugins/*` included) compilers, internal passes, and cross binaries while preserving `libLLVM*.so*` and `/usr/local/lib/gcc*/lib*.so*`

## Commands

```
pkg-slim enable [tiers...] [--ignore-dir <dir>] [--ignore <glob>]
pkg-slim ignore-dir <dir>...
pkg-slim ignore <glob>...
pkg-slim disable
pkg-slim status
```

`pkg-slim enable` replaces the enabled tier set on every call (while preserving `90-local.conf` and custom drop-ins), and enables all three tiers (`docs dev toolchain`) when no tier names are given. `90-local.conf` is managed by `pkg-slim`; hand-written UCL rules belong in separate `*.conf` files under `/usr/local/etc/pkg/daemonless-slim.d/`.

## Containerfile usage

```dockerfile
# Standard runtime image (postgres, jellyfin, qbittorrent, etc.)
RUN pkg-slim enable && \
    pkg update && \
    pkg install -y ${PACKAGES} && \
    pkg clean -ay && rm -rf /var/cache/pkg/* /var/db/pkg/repos/*

# Extra app-specific strip patterns
RUN pkg-slim enable \
        --ignore-dir /usr/local/share/chromium/locales \
        --ignore '/usr/local/llvm*/lib/LLVMPolly.so' && \
    pkg update && \
    pkg install -y ${PACKAGES} && \
    pkg clean -ay && rm -rf /var/cache/pkg/* /var/db/pkg/repos/*

# Keep headers, strip docs + compiler toolchains
RUN pkg-slim enable docs toolchain && \
    pkg update && pkg install -y ${PACKAGES}

# Downstream extension builder FROM postgres (cnpg-postgres, immich-postgres)
RUN pkg-slim disable && \
    pkg update && pkg install -fy postgresql18-server && ...
```

`base-core` enables `docs` by default so compilers and headers stay intact unless `dev` or `toolchain` are enabled; images needing docs or man pages can run `pkg-slim disable`.

## Package, install, and test

```
make pkg OUTDIR=/tmp
pkg add /tmp/pkg-slim-*.pkg
install -m 644 /usr/local/share/pkg-slim/pkg.conf /usr/local/etc/pkg.conf

make install
install -m 644 /usr/local/share/pkg-slim/pkg.conf /usr/local/etc/pkg.conf

make lint
make test
make container-test
```

Before uninstalling with `pkg delete pkg-slim`, run `pkg-slim disable` so any `90-local.conf` drop-in does not remain active.
