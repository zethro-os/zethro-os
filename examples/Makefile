# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# The examples of Zethro OS (05-shell-tools DV-01). `make` builds the C and the Zig program,
# `make run` builds them and runs all three, `make clean` removes what was built. Zig keeps
# its cache in .zig-cache beside the sources.

all: hello-c hello-zig

hello-c: hello.c
	cc -Wall -Wextra -O2 -o $@ hello.c

hello-zig: hello.zig
	zig build-exe -O ReleaseSafe -femit-bin=$@ --cache-dir .zig-cache hello.zig

run: all
	./hello-c
	python3 hello.py
	./hello-zig 2>&1

clean:
	rm -rf hello-c hello-zig hello-zig.o .zig-cache

.PHONY: all run clean
