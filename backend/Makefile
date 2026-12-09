SBCL ?= sbcl

ASDF_RUN = $(SBCL) --non-interactive --eval '(require :asdf)' \
	--eval '(asdf:load-asd (truename "vendor/cl-dbquery/dbquery.asd"))' \
	--eval '(asdf:load-asd (truename "dnsmasq-web-config.asd"))'

export DB_PATH SQL_PATH

.PHONY: build test migrate

test:
	$(ASDF_RUN) --eval '(asdf:test-system :dnsmasq-web-config)'

build:
	$(ASDF_RUN) --eval '(asdf:make :dnsmasq-web-config)'

migrate:
	@if [ -z "$$DB_PATH" ] || [ -z "$$SQL_PATH" ]; then \
		printf '%s\n' 'Usage: make migrate DB_PATH=<db-file> SQL_PATH=<sql-file>' >&2; \
		exit 2; \
	fi
	@if [ ! -f "$$SQL_PATH" ]; then \
		printf 'SQL file not found: %s\n' "$$SQL_PATH" >&2; \
		exit 2; \
	fi
	sqlite3 -batch -bail -init /dev/null -- "$$DB_PATH" < "$$SQL_PATH"
