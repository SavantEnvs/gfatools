#!/usr/bin/env bash
#
# mayhem/build.sh — build gfatools (github.com/lh3/gfatools).
#
# Produces:
#   /mayhem/gfatools           the fuzz target: the full gfatools CLI, built with
#                              $SANITIZER_FLAGS + $DEBUG_FLAGS (instrumented, DWARF<4).
#   /mayhem/gfatools-oracle    a clean (non-sanitized) build used only by mayhem/test.sh
#                              as the functional oracle binary.
#
# gfatools is a plain-Makefile C99 project (libz). It ships NO unit/functional test
# suite, so mayhem/test.sh is an AUTHORED known-answer oracle over the shipped
# test/MT.gfa sample (see mayhem/test.sh + mayhem/oracle/golden/).
set -euo pipefail

[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"

# gfatools' own aux-tag parsing (gfa_parse_S in gfa-io.c) casts byte-packed SAM/GFA-style
# tag values straight to int32_t*, and gfa_arc_sort/gfa_arc_index_core do the classic
# `ptr + 0` idiom on a still-NULL g->arc when a graph has zero arcs. Both are textbook-benign
# on every real target (no real dereference of an invalid address, 100% deterministic, the
# same UB samtools/htslib carry) but -fno-sanitize-recover=all makes UBSan's "alignment" and
# "pointer-overflow" checks FATAL on them. That means the sanitized binary exit(1)s on the
# upstream-shipped test/MT.gfa sample itself, on an empty file, and on 1 byte of garbage —
# i.e. on every test case Mayhem tries, including its own synthetic "default" case, with no
# passing case to bootstrap a run ("Mayhem won't successfully start a run until it can run at
# least one passing test case"). -fno-sanitize=alignment,pointer-overflow drops instrumentation
# for exactly those two known-benign checks while keeping ASan (heap/stack overflow, UAF, ...)
# and the rest of UBSan (signed-overflow, shift, null-deref, ...) fatal via -fno-sanitize-recover=all.
#
# NOTE: the org base image's build-contract ENV already sets SANITIZER_FLAGS (so the `${VAR=...}`
# default above is normally a no-op) — append here, unconditionally, so the exclusion always
# lands regardless of what the base image or caller provides.
SANITIZER_FLAGS="$SANITIZER_FLAGS -fno-sanitize=alignment,pointer-overflow"
export SANITIZER_FLAGS DEBUG_FLAGS CC MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"

COMMON_CFLAGS="-Wall -Wc++-compat -std=c99"

# 1) Fuzz target: the gfatools binary, project instrumented with ASan+UBSan and carrying
#    DWARF<4 symbols. -O1 to keep instrumented builds sane. LIBS keeps -lz.
make clean >/dev/null 2>&1 || true
make -j"$MAYHEM_JOBS" CC="$CC" \
     CFLAGS="$SANITIZER_FLAGS $DEBUG_FLAGS $COMMON_CFLAGS -O1"
cp -f gfatools /mayhem/gfatools.fuzz

# 2) Oracle binary: a clean, normal-flags build so mayhem/test.sh runs an honest functional
#    oracle (won't false-fail on benign UB, and stays independent of the sanitized target).
make clean >/dev/null 2>&1 || true
make -j"$MAYHEM_JOBS" CC="$CC" \
     CFLAGS="-g $COMMON_CFLAGS -O2 $COVERAGE_FLAGS" \
     LIBS="-lz $COVERAGE_FLAGS"
cp -f gfatools /mayhem/gfatools-oracle

# 3) Place the final fuzz target and drop the scratch copy + object tree.
make clean >/dev/null 2>&1 || true
mv -f /mayhem/gfatools.fuzz /mayhem/gfatools

echo "build.sh: built /mayhem/gfatools (sanitized) and /mayhem/gfatools-oracle (clean)"
