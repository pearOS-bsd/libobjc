// SPDX-License-Identifier: BSD-2-Clause
// Second differential program: the runtime SPIs real apps lean on, under load.  Weak references, associated objects, autorelease pools,
// side-table reference counts, tagged pointers, class lists, forwarding, exceptions.  Every line it prints is deterministic;
// test/mac-test.sh runs it against Apple's libobjc and ours and diffs the output.  The first line names the libobjc really loaded.
#import <objc/runtime.h>
#import <objc/message.h>
#import <objc/NSObject.h>
#import <objc/objc-exception.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern void *objc_autoreleasePoolPush(void);
extern void objc_autoreleasePoolPop(void *);
extern id objc_initWeak(id *, id);
extern id objc_storeWeak(id *, id);
extern id objc_loadWeakRetained(id *);
extern void objc_destroyWeak(id *);
extern void objc_copyWeak(id *, id *);
extern void objc_moveWeak(id *, id *);
extern id objc_retainAutoreleaseReturnValue(id);
extern id objc_autoreleaseReturnValue(id);
extern id objc_retainAutoreleasedReturnValue(id);
extern id objc_retain(id);
extern void objc_release(id);
extern id objc_autorelease(id);
extern uintptr_t _objc_rootRetainCount(id);
extern void _objc_autoreleasePoolPrint(void);

static atomic_int live, deallocated;
@interface Obj : NSObject { int pad[4]; } @end
@implementation Obj
+ (id)alloc { atomic_fetch_add(&live, 1); return [super alloc]; }
- (void)dealloc { atomic_fetch_sub(&live, 1); atomic_fetch_add(&deallocated, 1); [super dealloc]; }
@end
@interface Fwd : NSObject @end
@implementation Fwd
+ (BOOL)resolveInstanceMethod:(SEL)s { if (s == sel_registerName("lazy")) { class_addMethod(self, s, imp_implementationWithBlock(^int(id x) { return 77; }), "i@:"); return YES; } return NO; }
@end

// objc_loadWeak retains and autoreleases: that would keep the object alive until the pool drains; compare without keeping
static id lw(id *w) { id r = objc_loadWeakRetained(w); if (r) objc_release(r); return r; }
#define P(...) printf(__VA_ARGS__)

static void *weak_worker(void *arg) {
	long t = (long)arg;
	for (int i = 0; i < 3000; i++) {
		@autoreleasepool {
			Obj *o = [Obj new]; id w1 = nil, w2 = nil;
			objc_initWeak(&w1, o); objc_initWeak(&w2, o);
			if (lw(&w1) != o) abort();
			objc_storeWeak(&w2, nil);
			objc_setAssociatedObject(o, (void *)(t + 1), [NSObject new], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
			[o release];
			if (lw(&w1) != nil) abort();
			objc_destroyWeak(&w1); objc_destroyWeak(&w2);
		}
	}
	return NULL;
}
static Obj *shared;
static void *race_worker(void *arg) {
	// the same object weakly held and released from several threads at once
	id w = nil; for (int i = 0; i < 5000; i++) {
		objc_initWeak(&w, shared); id r = objc_loadWeakRetained(&w); if (r) objc_release(r); objc_storeWeak(&w, nil);
	}
	return NULL;
}
static void *pool_worker(void *arg) {
	for (int i = 0; i < 2000; i++) {
		void *a = objc_autoreleasePoolPush();
		for (int j = 0; j < 40; j++) objc_autorelease([Obj new]);	// more than one page of 512 now and then
		void *b = objc_autoreleasePoolPush();
		for (int j = 0; j < 600; j++) objc_autorelease([Obj new]);
		objc_autoreleasePoolPop(b);
		objc_autoreleasePoolPop(a);
	}
	return NULL;
}

// getClass hook: Apple's runtime asks it for names it cannot find; it chains to the previous hook
static objc_hook_getClass prevGetClass; static atomic_int hookCalls;
static BOOL myGetClass(const char *name, Class *out) {
	if (!strcmp(name, "HookMadeClass")) { atomic_fetch_add(&hookCalls, 1); *out = [Obj class]; return YES; }
	return prevGetClass ? prevGetClass(name, out) : NO;
}
static atomic_int caught, finallyRan;
static void thrower(int depth) { if (depth == 0) @throw [NSException exceptionWithName:@"Deep" reason:@"r" userInfo:nil]; thrower(depth - 1); }
static void *exc_worker(void *arg) {
	for (int i = 0; i < 2000; i++) {
		@try { @try { thrower(i % 17); } @finally { atomic_fetch_add(&finallyRan, 1); } }
		@catch (NSException *e) { if ([[e name] isEqual:@"Deep"]) atomic_fetch_add(&caught, 1); }
	}
	return NULL;
}

int main(void) {
	setvbuf(stdout, NULL, _IONBF, 0);
	Dl_info di; dladdr((void *)class_getName, &di); P("loaded %s\n", di.dli_fname);
	pthread_t th[6];

	// weak references
	{
		Obj *o = [Obj new]; id w[4] = {0}; for (int i = 0; i < 4; i++) objc_initWeak(&w[i], o);
		id c = nil; objc_copyWeak(&c, &w[0]); id m = nil; objc_moveWeak(&m, &w[1]);
		P("weak: copy %d move %d old %d\n", c == o, m == o, w[1] == nil);
		Obj *o2 = [Obj new]; objc_storeWeak(&w[2], o2);
		P("weak: retarget %d %d\n", lw(&w[2]) == o2, lw(&w[3]) == o);
		[o release];
		P("weak: after release %d %d %d %d\n", lw(&c) == nil, lw(&m) == nil, lw(&w[3]) == nil, lw(&w[2]) == o2);
		[o2 release]; objc_destroyWeak(&c); objc_destroyWeak(&m);
		id tp = objc_retain((id)[NSNumber class]); P("weak: class object %d\n", tp != nil);
	}
	for (long i = 0; i < 6; i++) pthread_create(&th[i], NULL, weak_worker, (void *)i);
	for (int i = 0; i < 6; i++) pthread_join(th[i], NULL);
	P("weak: threaded live %d deallocated %d\n", atomic_load(&live), atomic_load(&deallocated));
	shared = [Obj new];
	for (int i = 0; i < 6; i++) pthread_create(&th[i], NULL, race_worker, NULL);
	for (int i = 0; i < 6; i++) pthread_join(th[i], NULL);
	P("weak: race retain count %lu\n", (unsigned long)_objc_rootRetainCount(shared));
	[shared release];
	P("weak: race live %d\n", atomic_load(&live));

	// associated objects
	{
		Obj *o = [Obj new]; static char k1, k2, k3, k4;
		objc_setAssociatedObject(o, &k1, [Obj new], OBJC_ASSOCIATION_RETAIN);
		objc_setAssociatedObject(o, &k2, [Obj new], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		objc_setAssociatedObject(o, &k3, @"copied", OBJC_ASSOCIATION_COPY);
		objc_setAssociatedObject(o, &k4, (id)0x1234, OBJC_ASSOCIATION_ASSIGN);
		P("assoc: live %d get %d %d %d %p\n", atomic_load(&live), objc_getAssociatedObject(o, &k1) != nil, objc_getAssociatedObject(o, &k2) != nil, objc_getAssociatedObject(o, &k3) != nil, objc_getAssociatedObject(o, &k4));
		objc_setAssociatedObject(o, &k1, nil, OBJC_ASSOCIATION_ASSIGN);
		P("assoc: after nil %d live %d\n", objc_getAssociatedObject(o, &k1) == nil, atomic_load(&live));
		objc_removeAssociatedObjects(o);
		P("assoc: after remove %d %d live %d\n", objc_getAssociatedObject(o, &k2) == nil, objc_getAssociatedObject(o, &k4) == nil, atomic_load(&live));
		objc_setAssociatedObject(o, &k1, [Obj new], OBJC_ASSOCIATION_RETAIN);
		[o release];
		P("assoc: released with association live %d\n", atomic_load(&live));
	}

	// autorelease pools under load
	{
		int before = atomic_load(&deallocated);
		for (int i = 0; i < 6; i++) pthread_create(&th[i], NULL, pool_worker, NULL);
		for (int i = 0; i < 6; i++) pthread_join(th[i], NULL);
		P("pool: deallocated %d live %d\n", atomic_load(&deallocated) - before, atomic_load(&live));
		void *a = objc_autoreleasePoolPush(); void *b = objc_autoreleasePoolPush();
		id o = [Obj new]; objc_autorelease(o);
		objc_autoreleasePoolPop(a);	// pops the inner one with it
		(void)b; P("pool: outer pop frees inner %d\n", atomic_load(&live));
		Obj *r = [Obj new]; id x = objc_autoreleaseReturnValue(r); id y = objc_retainAutoreleasedReturnValue(x);
		P("pool: return value handoff %d count %lu\n", x == y, (unsigned long)_objc_rootRetainCount(y)); objc_release(y);
	}

	// retain counts, side table, tagged pointers
	{
		Obj *o = [Obj new]; for (int i = 0; i < 1000; i++) objc_retain(o);
		P("rc: %lu\n", (unsigned long)_objc_rootRetainCount(o));
		for (int i = 0; i < 1000; i++) objc_release(o);
		P("rc: back to %lu\n", (unsigned long)_objc_rootRetainCount(o)); [o release];
		id n = [NSNumber numberWithInt:5];
		P("tagged: %d %s retain %p\n", (int)(((uintptr_t)n & 1) || ((uintptr_t)n >> 63)), object_getClassName(n), objc_retain(n) == n ? (void *)1 : (void *)0);
	}

	// class lists and forwarding
	{
		unsigned n; Class *cs = objc_copyClassList(&n); int mine = 0; for (unsigned i = 0; i < n; i++) if (!strcmp(class_getName(cs[i]), "Obj") || !strcmp(class_getName(cs[i]), "Fwd")) mine++; free(cs);
		P("classes: mine %d ge100 %d\n", mine, n >= 100);
		Fwd *f = [Fwd new]; P("fwd: lazy %d\n", ((int (*)(id, SEL))objc_msgSend)(f, sel_registerName("lazy")));
		P("fwd: unknown responds %d\n", [f respondsToSelector:sel_registerName("zzz")]);
		@try { [f performSelector:sel_registerName("zzz")]; } @catch (NSException *e) { P("exception: %s\n", [[e name] UTF8String]); }
	}
	// image class names, runtime hooks, exceptions across threads
	{
		const char *img = class_getImageName([Obj class]); unsigned n = 0; const char **names = objc_copyClassNamesForImage(img, &n); int mine = 0;
		for (unsigned i = 0; i < n; i++) if (!strcmp(names[i], "Obj") || !strcmp(names[i], "Fwd")) mine++;
		free(names); P("image: classes in the executable %d, Obj is in it %d\n", n < 50, mine);
		const char *fimg = class_getImageName([NSObject class]); names = objc_copyClassNamesForImage(fimg, &n);
		int hasNS = 0; for (unsigned i = 0; i < n; i++) if (!strcmp(names[i], "NSObject")) hasNS = 1; free(names);
		P("image: NSObject listed %d none for bogus %d\n", hasNS, objc_copyClassNamesForImage("/no/such/image", &n) == NULL && n == 0);
		const char **imgs = objc_copyImageNames(&n); int foundObjc = 0; for (unsigned i = 0; i < n; i++) if (strstr(imgs[i], "libobjc")) foundObjc = 1; free(imgs);
		P("image: libobjc in image list %d\n", foundObjc);
		objc_setHook_getClass(myGetClass, &prevGetClass);
		P("hook: lookup %d class %s calls %d\n", objc_getClass("HookMadeClass") != nil, class_getName(objc_getClass("HookMadeClass")), atomic_load(&hookCalls));
		P("hook: unknown still nil %d\n", objc_getClass("NoSuchClassAnywhere") == nil);
		P("hook: existing untouched %d\n", objc_getClass("NSObject") == [NSObject class]);
		for (int i = 0; i < 6; i++) pthread_create(&th[i], NULL, exc_worker, NULL);
		for (int i = 0; i < 6; i++) pthread_join(th[i], NULL);
		P("exceptions: caught %d finally %d\n", atomic_load(&caught), atomic_load(&finallyRan));
		@try { objc_exception_throw([NSException exceptionWithName:@"Direct" reason:nil userInfo:nil]); } @catch (id e) { P("exceptions: direct %s\n", [[e name] UTF8String]); }
		@try { @throw @"a string"; } @catch (NSString *e) { P("exceptions: non-NSException %s\n", [e UTF8String]); }
		@try { @try { @throw @"inner"; } @catch (id e) { @throw; } } @catch (id e) { P("exceptions: rethrow %s\n", [e UTF8String]); }
	}
	P("done\n");
	return 0;
}
