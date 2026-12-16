#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# On a Mac (x86_64): test/diff.m against Apple's libobjc and against ours; then Apple's own objc4 test suite both ways.
#   sh test/mac-test.sh ROOT [suite]      ROOT holds usr/lib/libobjc.A.dylib (tools/build.sh)
R=$(cd "$(dirname "$0")/.." && pwd); ROOT=$(cd "$1" && pwd) || exit 1; T=${TMPDIR:-/tmp}/objc-test.$$; mkdir -p $T
codesign -f -s - $ROOT/usr/lib/libobjc.A.dylib $ROOT/usr/lib/libobjc-trampolines.dylib || exit 1
clang -arch x86_64 -fno-objc-arc -fobjc-exceptions -w -lobjc -o $T/diff $R/test/diff.m || exit 1
$T/diff > $T/apple.txt; echo "apple status $?"
DYLD_PRINT_LIBRARIES=1 DYLD_LIBRARY_PATH=$ROOT/usr/lib $T/diff > $T/ours.txt 2>$T/dyld.txt; st=$?; echo "ours status $st"
grep libobjc $T/dyld.txt
head -1 $T/apple.txt; head -1 $T/ours.txt
grep -q "^loaded $ROOT/usr/lib/libobjc.A.dylib" $T/ours.txt || { echo "FAIL: our library was not the one loaded"; cat $T/ours.txt; tail -20 $T/dyld.txt; exit 1; }
sed 1d $T/apple.txt > $T/a; sed 1d $T/ours.txt > $T/o; cp $T/a $T/diff.ref
diff -u $T/a $T/o || { echo "FAIL: behaviour differs"; exit 1; }
[ $st = 0 ] || exit 1
echo "diff.m: identical ($(wc -l < $T/o | tr -d ' ') lines)"; cat $T/o
# Foundation and Swift programs: Apple's frameworks on top of each libobjc
clang -arch x86_64 -fobjc-arc -fobjc-exceptions -w -framework Foundation -lobjc -o $T/foundation $R/test/foundation.m || exit 1
clang -arch x86_64 -fno-objc-arc -fobjc-exceptions -w -framework Foundation -lobjc -o $T/spi $R/test/spi.m || exit 1
clang -arch x86_64 -fno-objc-arc -fobjc-exceptions -w -lobjc -o $T/spi-core $R/test/spi-core.m || exit 1
swiftc -target x86_64-apple-macosx14.0 -o $T/swift $R/test/swift.swift || exit 1
for p in foundation spi spi-core swift; do
	$T/$p > $T/apple.txt 2>/dev/null; a=$?
	DYLD_LIBRARY_PATH=$ROOT/usr/lib $T/$p > $T/ours.txt 2>$T/err.txt; b=$?
	grep -q "^loaded $ROOT/usr/lib/libobjc.A.dylib" $T/ours.txt || { echo "FAIL: $p did not load our library"; cat $T/ours.txt $T/err.txt; exit 1; }
	sed 1d $T/apple.txt > $T/a; sed 1d $T/ours.txt > $T/o; [ $p = spi-core ] && cp $T/a $T/spi-core.ref
	diff -u $T/a $T/o && [ $a = $b ] && [ $a = 0 ] || { echo "FAIL: $p: status apple $a ours $b"; tail -5 $T/err.txt; exit 1; }
	echo "$p: identical ($(wc -l < $T/o | tr -d ' ') lines)"
done
[ -n "$LOGDIR" ] && cp $T/diff $LOGDIR/diff.x86_64 && cp $T/foundation $LOGDIR/foundation.x86_64 && cp $T/spi-core $LOGDIR/spi-core.x86_64 && cp $T/spi-core.ref $T/diff.ref $LOGDIR/
[ "$2" = suite ] || exit 0

# Apple's objc4 test suite (upstream/objc4/test, APSL-2.0), once with the system's libobjc and once with ours (test.pl ROOT=).
# The private headers the tests include are not in the SDK: both runs get the same ones (CPATH).
H=$R/src/runtime; mkdir -p $T/hdr/objc $ROOT/usr/include/objc $ROOT/usr/local/include/objc
for h in objc-abi.h objc-internal.h objc-gdb.h objc-auto.h maptable.h hashtable.h hashtable2.h NSObject-private.h NSObject-internal.h; do cp $H/$h $T/hdr/objc/; done
# what Apple's internal SDK defines and the public one does not
for h in $T/hdr/objc/*.h; do { printf '#ifndef __BRIDGEOS_UNAVAILABLE\n#define __BRIDGEOS_UNAVAILABLE\n#endif\n'; cat $h; } > $h.new && mv $h.new $h; done
export CPATH=$T/hdr
for who in apple ours; do
	rm -rf $T/s $T/runtime; cp -R $R/upstream/objc4/test $T/s; cp -R $R/upstream/objc4/runtime $T/runtime	# test.h includes ../runtime/isa.h
	arg=; [ $who = ours ] && arg="ROOT=$ROOT"
	mv $T/s $T/s-$who
	# test.pl has no time limit per test: one hung test would hang the run
	printf '#!/bin/sh\nexec /usr/bin/perl -e '"'"'alarm 150; exec "/usr/bin/env", @ARGV'"'"' -- "$@"\n' > $T/limit.sh; chmod 755 $T/limit.sh
	(cd $T/s-$who && perl -e 'alarm 2700; exec @ARGV' perl test.pl ARCH=x86_64 MEM=mrc,arc LANGUAGE=objective-c,objective-c++ PARALLELBUILDS=4 BUILDDIR=$T/b-$who RUNSCRIPT=$T/limit.sh $arg > $T/suite-$who.log 2>&1) &
done
wait
for who in apple ours; do
	grep -q '^note: [0-9]* configurations' $T/suite-$who.log || { echo "FAIL: suite $who did not finish"; tail -40 $T/suite-$who.log; [ -n "$LOGDIR" ] && cp $T/suite-*.log $LOGDIR/; exit 1; }
	# one line "configuration test" per failure, and the counts
	awk '/^note: ARCH=/ { cfg=""; for (i=2;i<=NF;i++) if ($i ~ /^(LANGUAGE|MEM)=/) cfg=cfg $i "," }
	     /^note: [0-9]+ tests, failures: / && cfg != "" { sub(/^.*failures: /, ""); n=split($0, f, /, */); for (i=1;i<=n;i++) print cfg " " f[i]; cfg="" }' $T/suite-$who.log | LC_ALL=C sort > $T/fail-$who
	echo "suite $who: $(grep -c . $T/fail-$who) failures; $(grep '^note: [0-9]* configurations' $T/suite-$who.log); $(grep '^note: [0-9]* tests' $T/suite-$who.log | tail -1 | sed 's/, failures.*//; s/note: //')"
done
[ -n "$LOGDIR" ] && cp $T/suite-*.log $T/fail-* $LOGDIR/
# the ours run really loaded our library
exe=$(find $T/b-ours -type f -name msgSend.exe -not -path "*.dSYM*" | head -1)
[ -n "$exe" ] && (cd $(dirname $exe) && DYLD_PRINT_LIBRARIES=1 DYLD_LIBRARY_PATH=$ROOT/usr/lib ./msgSend.exe 2>&1 | grep -q "$ROOT/usr/lib/libobjc.A.dylib") || { echo "FAIL: the suite did not load our library ($exe)"; exit 1; }
worse=$(LC_ALL=C comm -13 $T/fail-apple $T/fail-ours)
# leaks(1) sometimes cannot attach to the test process on a loaded runner ("_dyld_process_info_create() failed"); that says nothing about libobjc
for n in $(echo "$worse" | awk '{print $2}' | sort -u); do
	if grep -A40 "FAIL: /// test '$n'" $T/suite-ours.log | grep -q "leaks\[[0-9]*\]: \[fatal\] Process exists but _dyld_process_info_create() failed"; then
		echo "note: $n: leaks(1) could not attach to the process (runner), not counted"; worse=$(echo "$worse" | grep -v " $n\$")
	fi
done
[ -z "$worse" ] || { echo "FAIL: fails with our libobjc but not with Apple's:"; echo "$worse"; for n in $(echo "$worse" | awk '{print $2}' | sort -u | head -15); do grep -m1 -A25 "FAIL: /// test '$n'" $T/suite-ours.log | head -30; done; exit 1; }
echo "suite: no test fails with our library that passes with Apple's"
