# pkg-slim

Opt-in `FILES_IGNORE_GLOB` profile manager for Daemonless FreeBSD containers.

`/usr/local/etc/pkg.conf` sets `AUTOCLEAN = true;` and merges all drop-ins under `/usr/local/etc/pkg/daemonless-slim.d/*.conf` via `duplicate=merge`. `daemonless-slim.d/` starts empty so base images and multi-stage builders keep stock `pkg(8)` behavior until an image enables slimming.

## Tiers

Templates live in `/usr/local/etc/pkg/daemonless-slim.available/`:

- `10-docs.conf` (`docs`): `/usr/local/share/doc`, man pages, examples, info pages
- `20-dev.conf` (`dev`): `/usr/local/include`, `libdata/pkgconfig`, `*.a` static archives
- `30-toolchain.conf` (`toolchain`): LLVM/Clang, GCC, and GNU binutils compilers, internal passes, and cross binaries while preserving `libLLVM*.so*` and `/usr/local/lib/gcc*/lib*.so*`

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
    pkg update && pkg upgrade -fy -r FreeBSD-Ports && ...
```

Builder stages `FROM base-core` / `base-exec` and dev images (`code-server`, `home-assistant`) need no changes because slimming is opt-in.

## Install and test

```
make install
make lint
make test
make container-test
```
