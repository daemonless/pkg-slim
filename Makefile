PREFIX ?=	/usr/local
TEST_IMAGE ?=	ghcr.io/daemonless/base-exec:15.1-latest
PKG_CACHE_URL ?=

install:
	install -d $(DESTDIR)$(PREFIX)/bin \
	    $(DESTDIR)$(PREFIX)/etc \
	    $(DESTDIR)$(PREFIX)/etc/pkg/daemonless-slim.available \
	    $(DESTDIR)$(PREFIX)/etc/pkg/daemonless-slim.d \
	    $(DESTDIR)$(PREFIX)/share/info
	install -m 755 pkg-slim $(DESTDIR)$(PREFIX)/bin/pkg-slim
	install -m 644 conf/pkg.conf $(DESTDIR)$(PREFIX)/etc/pkg.conf
	install -m 644 conf/10-docs.conf conf/20-dev.conf conf/30-toolchain.conf \
	    $(DESTDIR)$(PREFIX)/etc/pkg/daemonless-slim.available/

lint:
	for f in pkg-slim tests/test-unit.sh tests/test-container.sh; do \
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

.PHONY: install lint test container-test
