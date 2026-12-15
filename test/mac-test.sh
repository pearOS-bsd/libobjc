#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# On a Mac (x86_64): test/diff.m against Apple's libobjc and against ours; then Apple's own objc4 test suite both ways.
#   sh test/mac-test.sh ROOT [suite]      ROOT holds usr/lib/libobjc.A.dylib (tools/build.sh)
R=$(cd "$(dirname "$0")/.." && pwd); ROOT=$(cd "$1" && pwd) || exit 1; T=${TMPDIR:-/tmp}/objc-test.$$; mkdir -p $T
codesign -f -s - $ROOT/usr/lib/libobjc.A.dylib $ROOT/usr/lib/libobjc-trampolines.dylib || exit 1
clang -arch x86_64 -fno-objc-arc -fobjc-weak -fobjc-exceptions -w -lobjc -o $T/diff $R/test/diff.m || exit 1
$T/diff > $T/apple.txt; echo "apple status $?"
DYLD_PRINT_LIBRARIES=1 DYLD_LIBRARY_PATH=$ROOT/usr/lib $T/diff > $T/ours.txt 2>$T/dyld.txt; st=$?; echo "ours status $st"
grep libobjc $T/dyld.txt
head -1 $T/apple.txt; head -1 $T/ours.txt
grep -q "^loaded $ROOT/usr/lib/libobjc.A.dylib" $T/ours.txt || { echo "FAIL: our library was not the one loaded"; cat $T/ours.txt; tail -20 $T/dyld.txt; exit 1; }
sed 1d $T/apple.txt > $T/a; sed 1d $T/ours.txt > $T/o
diff -u $T/a $T/o || { echo "FAIL: behaviour differs"; exit 1; }
[ $st = 0 ] || exit 1
echo "diff.m: identical ($(wc -l < $T/o | tr -d ' ') lines)"; cat $T/o
[ "$2" = suite ] || exit 0

# Apple's objc4 test suite (upstream/objc4/test, APSL-2.0), once with the system's libobjc and once with ours (test.pl ROOT=)
H=$R/src/runtime; mkdir -p $ROOT/usr/include/objc $ROOT/usr/local/include/objc
for h in objc.h runtime.h message.h NSObject.h objc-api.h NSObjCRuntime.h objc-exception.h objc-sync.h; do cp $H/$h $ROOT/usr/include/objc/; done
cp $H/objc-internal.h $H/objc-abi.h $H/objc-gdb.h $H/objc-auto.h $H/maptable.h $H/hashtable.h $H/NSObject-private.h $ROOT/usr/local/include/objc/
for who in apple ours; do
	rm -rf $T/s; cp -R $R/upstream/objc4/test $T/s
	arg=; [ $who = ours ] && arg="ROOT=$ROOT"
	(cd $T/s && perl test.pl ARCH=x86_64 MEM=mrc,arc LANGUAGE=objective-c,objective-c++ PARALLELBUILDS=4 $arg > $T/suite-$who.log 2>&1)
	grep "^OK: \|^PASS: " $T/suite-$who.log | awk '{print $2}' | sort | uniq -c | awk '{print $2" "$1}' > $T/ok-$who
	echo "suite $who: $(awk '{s+=$2} END{print s+0}' $T/ok-$who) passes; $(tail -5 $T/suite-$who.log | tr '\n' ' ')"
done
cp $T/suite-*.log $T/ok-* ${LOGDIR:-$T}/
worse=$(join -a1 -e0 -o 0,1.2,2.2 $T/ok-apple $T/ok-ours | awk '$3<$2')
[ -z "$worse" ] || { echo "FAIL: passes with Apple's libobjc but not with ours (name apple ours):"; echo "$worse"; for n in $(echo "$worse" | awk '{print $1}' | head -15); do grep -m8 "FAIL: $n\b" $T/suite-ours.log; done; exit 1; }
echo "suite: every test that passes with Apple's library passes with ours"
