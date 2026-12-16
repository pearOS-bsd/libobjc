#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause (our script; the sources it compiles are Apple open source, APSL-2.0: src/)
# libobjc.A.dylib (and libobjc-trampolines.dylib) as x86_64 Mach-O, built on FreeBSD with llvm21 and no file of Apple's binaries:
#   sh tools/build.sh DYLDREPO WORK OUT
#   DYLDREPO: pearOS-bsd/dyld; WORK: the sources and header tree of dyld/tools/sdk/build-dyld.sh (run when WORK has none yet);
#   OUT: a root directory that gets usr/lib/libobjc.A.dylib and usr/lib/libobjc-trampolines.dylib
R=$(cd "$(dirname "$0")/.." && pwd); D=$(cd "$1" && pwd) || exit 1; W=$2; OUT=$3
[ -n "$OUT" ] || { echo "usage: $0 DYLDREPO WORK OUT"; exit 1; }
[ -d $W/dyld-sdk ] || sh $D/tools/sdk/build-dyld.sh $W || exit 1
CC=${CC:-/usr/local/llvm21/bin/clang}; CXX=${CXX:-/usr/local/llvm21/bin/clang++}; LD=${LD64:-/usr/local/llvm21/bin/ld64.lld}; NM=${NM:-/usr/local/llvm21/bin/llvm-nm}
I=$W/dyld-sdk/usr/include; C=$W/libcxx-cfg; L=$W/llvm-libcxx; RES=$($CC --print-resource-dir)/include
B=$W/libobjc-obj; rm -rf $B; mkdir -p $B/inc/objc $OUT/usr/lib
S=$R/src/runtime
cp $S/*.h $B/inc/objc/
mkdir -p $B/inc/mach-o; cp $W/cctools/include/mach-o/getsect.h $B/inc/mach-o/
# private headers that live in open sources whose whole include directory would shadow the SDK tree
mkdir -p $B/inc/os $B/inc/kern; cp $W/Libc/os/variant_private.h $W/Libc/os/linker_set.h $W/xnu/libsyscall/os/thread_self_restrict.h $B/inc/os/; cp $W/xnu/osfmk/kern/restartable.h $B/inc/kern/; cp $W/xnu/libkern/libkern/Block_private.h $B/inc/
# the version sets dyld_program_sdk_at_least() takes (dyld_fall_2018_os_versions ...), generated as dyld does
python3 $W/AvailabilityVersions/availability --preprocess $W/AvailabilityVersions/templates/dyld_version_defines.h $B/inc/mach-o/dyld_version_defines.h || exit 1
# objc-probes.h is made by dtrace(1) from the .d on a Mac: here every probe does nothing (no USDT probes in this build)
awk -F'[ \t(]+' '/probe /{ n=""; for (i=1;i<=NF;i++) if ($i=="probe") n=$(i+1); u=toupper(n); gsub(/__/,"_",u); printf "#define OBJC_RUNTIME_%s(...) ((void)0)\n#define OBJC_RUNTIME_%s_ENABLED() 0\n", u, u }' $S/objc-probes.d > $B/inc/objc-probes.h
NCPU=$(sysctl -n hw.ncpu 2>/dev/null || nproc)

INC="-I$R/src/include -I$B/inc -I$S -I$S/Threading -I$W/libplatform/private -I$W/libplatform/include -I$W/libpthread/private -I$W/libmalloc/private -I$W/dyld/include -isystem $C/avail -isystem $C -isystem $L/libcxx/include -isystem $L/libcxxabi/include -isystem $RES -isystem $I -isystem $L/libunwind/include"
# the flags of Apple's Xcode project (objc.xcodeproj, target objc)
F="--target=x86_64-apple-macosx14.0 -nostdinc -nostdinc++ $INC -D__PEAR_OBJC_BUILD__=1 -DNDEBUG=1 -DOS_OBJECT_USE_OBJC=0 -DXNU_PLATFORM_MacOSX -D_DONT_USE_CTYPE_INLINE_ -D_LIBCPP_DISABLE_AVAILABILITY -DDYLD_EXCLAVEKIT_UNAVAILABLE= -DDYLD_DRIVERKIT_UNAVAILABLE= -Os -fdollars-in-identifiers -fno-objc-convert-messages-to-runtime-calls -fno-stack-protector -fblocks"
CXXF="$F -std=gnu++20 -include $C/dyld_prelude.h -include pear_objc_prelude.h -fno-exceptions -fno-rtti -fno-threadsafe-statics -w"

cat > $B/cc.sh <<CC1
o=$B/\$(basename \$1 | tr . _).o
case \$1 in
*/objc-exception.mm|*/objc-auto.mm) $CXX $CXXF -x objective-c++ -fexceptions -c \$1 -o \$o 2>\$o.err ;;
*.m) $CC $F -include $C/dyld_prelude.h -w -x objective-c -c \$1 -o \$o 2>\$o.err ;;
*.mm) $CXX $CXXF -x objective-c++ -c \$1 -o \$o 2>\$o.err ;;
*.s) $CC $F -x assembler-with-cpp -D__ASSEMBLER__ -c \$1 -o \$o 2>\$o.err ;;
*) $CC $F -include $C/dyld_prelude.h -std=gnu11 -w -c \$1 -o \$o 2>\$o.err ;;
esac && rm \$o.err
CC1
ls $S/*.mm $S/*.m $S/objc-sel-table.s $S/Messengers.subproj/objc-msg-x86_64.s $S/objc-test-env.c | xargs -n 1 -P $NCPU sh $B/cc.sh
n=$(ls $B/*.err 2>/dev/null | wc -l | tr -d ' ')
[ $n = 0 ] || { echo "$n files do not compile:"; for f in $B/*.err; do echo "== $f"; grep -m6 error: $f; done; exit 1; }

# the libraries it links against: text stubs made from the lists of the names taken from each (src/link), so no file of Apple's is needed
tbd() {	# install-name syms-file out
	{ printf -- "--- !tapi-tbd\ntbd-version: 4\ntargets: [ x86_64-macos ]\ninstall-name: '%s'\nexports:\n  - targets: [ x86_64-macos ]\n    symbols: [ " $1; sed "s/.*/'&'/" $2 | tr '\n' ',' | sed 's/,$//'; printf " ]\n...\n"; } > $3
}
tbd /usr/lib/libSystem.B.dylib $R/src/link/libSystem.syms $B/libSystem.tbd
tbd /usr/lib/libc++abi.dylib $R/src/link/libc++abi.syms $B/libc++abi.tbd
tbd /usr/lib/libc++.1.dylib $R/src/link/libc++.syms $B/libc++.tbd
# minos 10.9: ld64 warns for every program whose deployment target is older than the dylib's, which Apple's copy (a .tbd in the SDK) never does
V="-arch x86_64 -platform_version macos 10.9 14.0"
$LD $V -dylib -install_name /usr/lib/libobjc.A.dylib -current_version 228 -compatibility_version 1 -init_offsets -no_fixup_chains \
	-exported_symbols_list $R/src/libobjc.exports -o $OUT/usr/lib/libobjc.A.dylib $B/*.o \
	$B/libc++abi.tbd $B/libc++.tbd $B/libSystem.tbd || exit 1
# the trampolines of imp_implementationWithBlock are a library of their own (loaded by path from objc-block-trampolines.mm)
$CC $F -x assembler-with-cpp -D__ASSEMBLER__ -c $S/objc-blocktramps-x86_64.s -o $B/tramps.tr || exit 1
$LD $V -dylib -install_name /usr/lib/libobjc-trampolines.dylib -current_version 228 -compatibility_version 1 -o $OUT/usr/lib/libobjc-trampolines.dylib $B/tramps.tr $B/libSystem.tbd || exit 1
$NM -g -j --defined-only $OUT/usr/lib/libobjc.A.dylib | sort > $B/exports.txt
echo "built: libobjc.A.dylib $(wc -c < $OUT/usr/lib/libobjc.A.dylib | tr -d ' ') bytes, $(wc -l < $B/exports.txt | tr -d ' ') exports"
