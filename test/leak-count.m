#import <objc/NSObject.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
int main(int argc, char **argv) {
	id obj = [NSObject new];
	char cmd[256]; snprintf(cmd, sizeof cmd, "/usr/bin/leaks --hex --fullContent %d 2>&1 | sed -n '/leaks Report/,$p'", getpid());
	system(cmd); return 0;
}
