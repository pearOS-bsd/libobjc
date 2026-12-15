# Provenance — what was taken from other projects

Everything under `upstream/` is unmodified source of other open projects, copied for study and as the starting point of our implementation.  Each folder keeps the licence files it came with.  Our own changes are made outside `upstream/` (or marked in the file).  Sources only: binary files and files over 1 MB were left out.

| folder | origin | commit | licence | files |
|---|---|---|---|---|
| `upstream/objc4` | apple-oss-distributions/objc4 | `fb26509` | APSL 2.0 | 408 (2987 KB) |
| `upstream/libobjc2` | gnustep/libobjc2 | `a21ae93` | MIT: the GNUstep runtime, a different runtime kept as a reference | 205 (829 KB) |

## `src/` (our copy of objc4 that is built)

| path | from | changes |
|---|---|---|
| `src/runtime`, `src/unexported_symbols`, `src/APPLE_LICENSE` | `upstream/objc4` (objc4-951.1, `fb26509`), APSL 2.0 | each marked `Modified for pearOS`: `objc-config.h` (no Rosetta), `NSObject.mm` (swift_retain/release found with `dlsym`), `objc-runtime-new.mm` and `objc-internal.h` (method-change hook of libobjc 228) |
| `src/include`, `tools`, `test` | ours, BSD-2-Clause | headers that Apple's internal SDK has and the open sources do not |
| `src/libobjc.exports`, `src/link/*.syms` | symbol names of macOS 26.7.2 (names only) | the export list of Apple's libobjc and the names we import from each library |
