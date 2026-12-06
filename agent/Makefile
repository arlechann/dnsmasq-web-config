SBCL ?= sbcl

ASDF_RUN = $(SBCL) --non-interactive --eval '(require :asdf)' \
	--eval '(asdf:load-asd (truename "dnsmasq-web-config-agent.asd"))'

.PHONY: build test

build:
	$(ASDF_RUN) --eval '(asdf:make :dnsmasq-web-config-agent)'

test:
	$(ASDF_RUN) --eval '(asdf:test-system :dnsmasq-web-config-agent)'
