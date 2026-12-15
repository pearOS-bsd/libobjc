#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Where does the one 32-byte leak of faultLeaks/methodCacheLeaks come from?  Run on a Mac: sh test/leak-debug.sh ROOT
R=$(cd "$(dirname "$0")/.." && pwd); ROOT=$(cd "$1" && pwd) || exit 1; T=${TMPDIR:-/tmp}/leakdbg.$$; mkdir -p $T
codesign -f -s - $ROOT/usr/lib/libobjc.A.dylib $ROOT/usr/lib/libobjc-trampolines.dylib
cat > $T/l.m <<'EOT'
#import <objc/objc-sync.h>
#import <objc/NSObject.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
int main(int argc, char **argv) {
	id obj = [NSObject new];
	if (argc > 1) for (int i = 0; i < 3; i++) objc_sync_exit(obj);
	char cmd[512]; snprintf(cmd, sizeof cmd, "/usr/bin/leaks --traceTree=0 %d 2>&1; /usr/bin/leaks -nocontext %d 2>&1", getpid(), getpid());
	system(cmd);
	return 0;
}
EOT
clang -arch x86_64 -fno-objc-arc -w -lobjc -o $T/l $T/l.m || exit 1
for who in apple ours; do
	for arg in "" fault; do
		echo "=== $who ${arg:-plain}"
		env=; [ $who = ours ] && env="DYLD_LIBRARY_PATH=$ROOT/usr/lib"
		env MallocStackLogging=1 OBJC_DEBUG_SYNC_ERRORS=Fault $env $T/l $arg 2>&1 | grep -v -E "^$" | head -60
	done
done
