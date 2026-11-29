TEST_IMAGE ?=	ghcr.io/daemonless/base-exec:15.1-latest
PKG_CACHE_URL ?=
OUTDIR ?=	.

install:
	sh pkg/install.sh "$(DESTDIR)"

pkg:
	sh pkg/build.sh "$(OUTDIR)"

lint:
	for f in pkg-slim pkg/install.sh pkg/build.sh tests/test-unit.sh tests/test-container.sh; do \
	    sh -n "$$f" || exit 1; \
	done

test:
	sh tests/test-unit.sh

container-test:
	doas podman run --rm --network=host \
	    --annotation org.freebsd.jail.allow.sysvipc=true \
	    -e PKG_CACHE_URL="$(PKG_CACHE_URL)" \
	    --entrypoint /bin/sh \
	    -v "$(.CURDIR):/src:ro" $(TEST_IMAGE) /src/tests/test-container.sh

.PHONY: install pkg lint test container-test
