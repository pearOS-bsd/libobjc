// SPDX-License-Identifier: BSD-2-Clause
// Apple's Foundation and CoreFoundation on top of the libobjc under test (test/mac-test.sh diffs the outputs).
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <dlfcn.h>

@interface Thing : NSObject <NSCopying> @property (copy) NSString *name; @property int count; @end
@implementation Thing
- (id)copyWithZone:(NSZone *)z { Thing *t = [Thing new]; t.name = self.name; t.count = self.count; return t; }
- (NSUInteger)hash { return self.name.hash; }
@end
@interface Watcher : NSObject @property NSMutableString *log; @end
@implementation Watcher
- (void)observeValueForKeyPath:(NSString *)k ofObject:(id)o change:(NSDictionary *)c context:(void *)x {
	[self.log appendFormat:@"%@=%@ ", k, c[NSKeyValueChangeNewKey]];
}
- (void)note:(NSNotification *)n { [self.log appendFormat:@"note:%@ ", n.name]; }
@end
static void say(NSString *s) { puts(s.UTF8String); }

int main(void) {
	Dl_info di; dladdr((void *)class_getName, &di); printf("loaded %s\n", di.dli_fname);
	setvbuf(stdout, NULL, _IONBF, 0);
	__weak id gone;
	@autoreleasepool {
		NSMutableArray *a = [NSMutableArray array];
		for (int i = 0; i < 2000; i++) [a addObject:[NSString stringWithFormat:@"item %04d", (i * 7919) % 2000]];
		[a sortUsingSelector:@selector(compare:)];
		say([NSString stringWithFormat:@"array %lu %@ %@", a.count, a.firstObject, a.lastObject]);
		NSDictionary *d = @{ @"a": @1, @"b": @[ @2.5, @YES ], @"c": [NSDate dateWithTimeIntervalSince1970:0] };
		NSData *j = [NSJSONSerialization dataWithJSONObject:@{ @"a": d[@"a"], @"b": d[@"b"] } options:NSJSONWritingSortedKeys error:NULL];
		say([[NSString alloc] initWithData:j encoding:NSUTF8StringEncoding]);
		NSData *p = [NSPropertyListSerialization dataWithPropertyList:d format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
		say([NSString stringWithFormat:@"plist %lu bytes", p.length]);
		Thing *t = [Thing new]; Watcher *w = [Watcher new]; w.log = [NSMutableString string];
		[t addObserver:w forKeyPath:@"count" options:NSKeyValueObservingOptionNew context:NULL];
		t.count = 5; [t setValue:@"kvc" forKey:@"name"];
		say([NSString stringWithFormat:@"kvo class %s real %@ value %@", object_getClassName(t), t.class, [t valueForKey:@"name"]]);
		[t removeObserver:w forKeyPath:@"count"];
		say([NSString stringWithFormat:@"after %s", object_getClassName(t)]);
		[NSNotificationCenter.defaultCenter addObserver:w selector:@selector(note:) name:@"ping" object:nil];
		[NSNotificationCenter.defaultCenter postNotificationName:@"ping" object:nil];
		say(w.log);
		NSSet *set = [NSSet setWithObjects:t, [t copy], nil];
		say([NSString stringWithFormat:@"set %lu kind %d responds %d", set.count, [a isKindOfClass:NSArray.class], [a respondsToSelector:@selector(addObject:)]]);
		__block long sum = 0;
		dispatch_apply(1000, DISPATCH_APPLY_AUTO, ^(size_t i) { @autoreleasepool { @synchronized (a) { sum += [[a[i] substringFromIndex:5] intValue]; } } });
		say([NSString stringWithFormat:@"threads %ld", sum]);
		@try { [a objectAtIndex:99999]; } @catch (NSException *e) { say([NSString stringWithFormat:@"caught %@", e.name]); }
		@try { [(id)t performSelector:NSSelectorFromString(@"nothing")]; } @catch (NSException *e) { say([NSString stringWithFormat:@"caught %@", e.name]); }
		NSError *err = nil; [NSString stringWithContentsOfFile:@"/no/such" encoding:4 error:&err];
		say([NSString stringWithFormat:@"error %@ %ld", err.domain, err.code]);
		gone = t; t = nil; set = nil;
	}
	printf("weak cleared %d\ndone\n", gone == nil);
	return 0;
}
