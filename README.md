# libobjc

The Objective-C runtime (`libobjc.A.dylib`).

**Status:** `libobjc.A.dylib` and `libobjc-trampolines.dylib` build as x86_64 Mach-O on FreeBSD (llvm21, `ld64.lld`) from objc4-951.1, with no file of Apple's binaries.  It exports the same 409 names as Apple's libobjc 228 (macOS 26.7.2).  It is not yet in the pearOS image.

    sh tools/build.sh DYLDREPO WORK OUT      # on FreeBSD: OUT/usr/lib/libobjc.A.dylib
    sh test/mac-test.sh OUT suite            # on an x86_64 Mac: against Apple's libobjc

## How it is tested
CI (`.github/workflows/objc4.yml`) builds on FreeBSD and runs on macOS: `test/diff.m` with both libraries (outputs must be identical, and the loaded image must be ours), then Apple's objc4 test suite with both (`test.pl ROOT=`).

## Result of the last CI run (macOS 26 Intel runner, 2026-12-15)
`diff.m`, a Foundation program and a Swift program print the same with Apple's libobjc and ours (the loaded image is checked).  Apple's objc4 test suite (208 test x configuration runs): 38 fail with Apple's library (the tests need Apple-internal build settings), 39 with ours.  `faultLeaks` and `methodCacheLeaks` failed only with ours, and `consolidatePoolPointers` only with Apple's (flaky).

**Cause of the two (2026-12-16):** one 32-byte block reported by `leaks(1)`: our own `header_info`.  Apple's libobjc is in the shared cache and gets a preoptimised one there; ours is not in the cache, so `addHeader` calloc'd it, and a header_info is reachable from its predecessor only through packed bits (`header_info_rw`), which a conservative scan cannot follow.  Fix: libobjc's own header_info lives in our `__DATA` (`src/runtime/objc-os.mm`).  Found with `test/memtrace.c` (allocation tracer) and `test/leak-count.m`; on macOS 26.7.2 `leaks` says 1 leak before and 0 after, 178 nodes as with Apple's.  CI after the fix: methodCacheLeaks passes; faultLeaks hit the 60 s limit of the suite runner (leaks(1) takes 5 to 35 s on the VM with Apple's library as well; 0 leaks in every run), so the limit is 150 s.

**In place of Apple's on a macOS 26.7.2 VM** (`test/session-mac.sh`, throwaway VM): Calculator, Preview, System Settings, Safari and Terminal, started with `open --env DYLD_LIBRARY_PATH=DIR`, map `libobjc.A.dylib` and `libobjc-trampolines.dylib` from DIR (checked in `vmmap`), Safari shows its start page.  The ControlCenter crash loop (BoardServices) and TextEdit's launch failure happen in the control run with an empty DIR as well.  Finder, Dock, SystemUIServer, ControlCenter and NotificationCenter do not take `launchctl setenv`; `test/session-agents.sh` boots out Apple's job and bootstraps a copy with `DYLD_LIBRARY_PATH` in the user domain (nothing under /System changes): all five then map our libobjc (and libdispatch.dylib when it is in DIR) and the desktop stays up for a 4 minute soak.  `test/spi.m` (weak references, associated objects, autorelease pools under 6 threads, side-table counts) gives identical output with Apple's and ours.
Under darwinator on the FreeBSD VM (Mac's cache mounted, ours first by `DYLD_LIBRARY_PATH`): `diff` and `foundation` programs, with our libobjc, our libdispatch and both, print the same as with the cache's.  With our own libSystem and no cache: see `NO-MAC-ROADMAP.md` (M2, CI `no-Mac M2`).

## Differences from Apple's library
* The method-change hook `_objc_setHook_methodSetImplementation` and `objc_debug_methodSetImplementationCallCount` are newer than the open source: written from the behaviour of the binary.  Hook arguments `(class, method, count, selectors, imps, kind)`; kind 1 `method_setImplementation` (class nil), 2 `method_exchangeImplementations` (once per method), 3 `class_replaceMethod` when it replaced (method nil), 4 `class_replaceMethodsBulk`; the counter grows by `count`, with or without a hook; the hook runs outside the runtime lock.
* No DTrace probes (`dtrace -h` of a Mac is not used).
* No Rosetta support.
* `libswiftCore` is not a load command (Apple: delay-init and upward link); the two functions are looked up on first use.
* No shared-cache preoptimisation data (the cache builder writes it into Apple's copy).
* Classic `LC_DYLD_INFO` fixups, not chained fixups (`ld64.lld` cannot encode one of them).
* arm64 is not built.

## Needed to run on pearOS without Apple's libraries
`libSystem.B.dylib` must export the names in `src/link/libSystem.syms`; `libc++abi.dylib` and `libc++.1.dylib` must exist (`src/link/libc++abi.syms`, `libc++.syms`).

## Upstream sources (starting point)
`upstream/` holds unmodified source of other open projects (see [PROVENANCE.md](PROVENANCE.md): origin, commit, licence), taken so that this repository starts from working code instead of from nothing.  Our own work goes beside it, not inside it.
The survey of the projects these come from: https://github.com/pearOS-bsd/docs/blob/main/development/EXISTING-PROJECTS.md
