FROM docker.io/library/node:24.23.0-trixie-slim AS frontend-build

WORKDIR /build/frontend
COPY frontend/package.json frontend/package-lock.json ./
RUN npm ci
COPY frontend/index.html frontend/tsconfig.json frontend/vite.config.ts ./
COPY frontend/src/ ./src/
RUN npm run build


FROM docker.io/library/debian:trixie-20261123-slim AS lisp-build

ARG QUICKLISP_DIST_VERSION=2026-01-01

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential ca-certificates curl libev-dev libsqlite3-dev libssl-dev sbcl sqlite3 \
    && rm -rf /var/lib/apt/lists/*

RUN curl --fail --silent --show-error --location \
        https://beta.quicklisp.org/quicklisp.lisp -o /tmp/quicklisp.lisp \
    && sbcl --non-interactive --load /tmp/quicklisp.lisp \
        --eval '(quicklisp-quickstart:install :path #P"/opt/quicklisp/" :dist-version (concatenate (quote string) "quicklisp/" (sb-ext:posix-getenv "QUICKLISP_DIST_VERSION")))'


FROM lisp-build AS backend-build

WORKDIR /build/backend
COPY backend/dnsmasq-web-config.asd backend/Makefile ./
COPY backend/src/ ./src/
COPY backend/vendor/cl-dbquery/ ./vendor/cl-dbquery/
COPY backend/db/migrate/ ./db/migrate/
RUN sbcl --non-interactive --load /opt/quicklisp/setup.lisp \
        --eval '(asdf:load-asd (truename "vendor/cl-dbquery/dbquery.asd"))' \
        --eval '(asdf:load-asd (truename "dnsmasq-web-config.asd"))' \
        --eval '(ql:quickload :dnsmasq-web-config)' \
        --eval '(asdf:make :dnsmasq-web-config)' \
    && make migrate DB_PATH=/build/hosts.sqlite3 SQL_PATH=db/migrate/00000000-ddl.sql


FROM lisp-build AS agent-build

WORKDIR /build/agent
COPY agent/dnsmasq-web-config-agent.asd ./
COPY agent/src/ ./src/
RUN sbcl --non-interactive --load /opt/quicklisp/setup.lisp \
        --eval '(asdf:load-asd (truename "dnsmasq-web-config-agent.asd"))' \
        --eval '(ql:quickload :dnsmasq-web-config-agent)' \
        --eval '(asdf:make :dnsmasq-web-config-agent)'


FROM scratch AS release-binaries

COPY --from=agent-build /build/agent/dnsmasq-web-config-agent /dnsmasq-web-config-agent/
COPY --from=backend-build /build/backend/dnsmasq-web-config /dnsmasq-web-config/
COPY --from=frontend-build /build/frontend/dist/ /dnsmasq-web-config/public/
COPY --from=backend-build /build/backend/db/migrate/00000000-ddl.sql /dnsmasq-web-config/db/migrate/


FROM docker.io/library/debian:trixie-20261123-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends libev4t64 libsqlite3-0 libssl3t64 libzstd1 \
    && rm -rf /var/lib/apt/lists/* \
    && install -d -m 0750 -o 10001 -g 10001 /var/lib/dnsmasq-web-config \
    && mkdir -p /run/dnsmasq-web-config-agent

WORKDIR /opt/dnsmasq-web-config
COPY --from=backend-build /build/backend/dnsmasq-web-config ./
COPY --from=frontend-build /build/frontend/dist/ ./public/
COPY --from=backend-build --chown=10001:10001 /build/hosts.sqlite3 /var/lib/dnsmasq-web-config/hosts.sqlite3

ENV DATABASE_PATH=/var/lib/dnsmasq-web-config/hosts.sqlite3 \
    AGENT_SOCKET_PATH=/run/dnsmasq-web-config-agent/agent.sock \
    BACKEND_ADDRESS=0.0.0.0 \
    BACKEND_PORT=5000

VOLUME ["/var/lib/dnsmasq-web-config"]
EXPOSE 5000
USER 10001:10001

ENTRYPOINT ["/opt/dnsmasq-web-config/dnsmasq-web-config"]
