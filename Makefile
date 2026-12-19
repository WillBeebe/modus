FARIC ?= ../fari/bin/faric

.PHONY: fari-sync fari-check test build

fari-sync:
	go -C tools/farisync run . -faric "$(FARIC)"

fari-check:
	go -C tools/farisync run . -faric "$(FARIC)" -check

test:
	./test.sh

build:
	./build.sh
