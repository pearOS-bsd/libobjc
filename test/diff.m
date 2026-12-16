// SPDX-License-Identifier: BSD-2-Clause
// The same program against Apple's libobjc and ours; test/mac-test.sh diffs the outputs.
// The first line names the libobjc that was really loaded (it is left out of the diff and checked on its own).
#import <objc/runtime.h>
#import <objc/message.h>
#import <objc/NSObject.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern void *objc_autoreleasePoolPush(void);
extern void objc_autoreleasePoolPop(void *);
extern id objc_initWeak(id *, id);
typedef void (*hook_t)(Class, Method, uint32_t, const SEL *, const IMP *, uint32_t);
extern void _objc_setHook_methodSetImplementation(hook_t, hook_t *) __attribute__((weak_import));
extern uint64_t objc_debug_methodSetImplementationCallCount __attribute__((weak_import));

@protocol Greets - (int)greet; @end
@interface Base : NSObject <Greets> { int _n; } @property int n; - (int)greet; - (int)other; @end
@implementation Base @synthesize n = _n; - (int)greet { return 1; } - (int)other { return 2; } @end
@interface Base (More) - (int)more; @end
@implementation Base (More) - (int)more { return 3; } @end
@interface Sub : Base @end
@implementation Sub - (int)greet { return 10 + [super greet]; } @end
static int deallocs, loads;
@interface Dies : NSObject @end
@implementation Dies + (void)load { loads++; } - (void)dealloc { deallocs++; [super dealloc]; } @end

static int nine(id s, SEL c) { (void)s; (void)c; return 9; }
static const char *mname(Method m) { return m ? sel_getName(method_getName(m)) : "-"; }
static void hook(Class c, Method m, uint32_t n, const SEL *sels, const IMP *imps, uint32_t kind) {
	printf("hook kind %u class %s method %s count %u:", kind, c ? class_getName(c) : "nil", mname(m), n);
	for (uint32_t i = 0; i < n; i++) printf(" %s%s", sel_getName(sels[i]), imps[i] ? "" : "(nil)");
	printf("\n");
}
static int cmp(const void *a, const void *b) { return strcmp(*(char *const *)a, *(char *const *)b); }
static void sorted(const char *what, const char **v, unsigned n) {
	qsort(v, n, sizeof *v, cmp); printf("%s:", what); for (unsigned i = 0; i < n; i++) printf(" %s", v[i]); printf("\n");
}

int main(void) {
	setvbuf(stdout, NULL, _IONBF, 0);
	Dl_info di; dladdr((void *)class_getName, &di); printf("loaded %s\n", di.dli_fname);
	void *pool = objc_autoreleasePoolPush();
	Sub *s = [Sub new]; s.n = 42;
	printf("msg %d %d %d n=%d\n", [s greet], [s other], [s more], s.n);
	printf("class %s super %s size %zu\n", object_getClassName(s), class_getName(class_getSuperclass([Sub class])), class_getInstanceSize([Sub class]));
	printf("conforms %d %d\n", class_conformsToProtocol([Base class], @protocol(Greets)), class_conformsToProtocol([Sub class], @protocol(Greets)));
	printf("responds %d %d\n", [s respondsToSelector:@selector(greet)], [s respondsToSelector:sel_registerName("nope")]);
	unsigned n; const char *v[64];
	Method *ml = class_copyMethodList([Base class], &n); for (unsigned i = 0; i < n; i++) v[i] = sel_getName(method_getName(ml[i])); free(ml); sorted("methods", v, n);
	Ivar *il = class_copyIvarList([Base class], &n); for (unsigned i = 0; i < n; i++) v[i] = ivar_getName(il[i]); free(il); sorted("ivars", v, n);
	printf("enc %s\n", method_getTypeEncoding(class_getInstanceMethod([Base class], @selector(greet))));
	Class K = objc_allocateClassPair([Base class], "Made", 0);
	class_addIvar(K, "x", sizeof(long), 3, "q"); class_addMethod(K, sel_registerName("nine"), (IMP)nine, "i@:"); objc_registerClassPair(K);
	id k = class_createInstance(K, 0);
	printf("made %s %d offset %td lookup %d\n", object_getClassName(k), ((int (*)(id, SEL))objc_msgSend)(k, sel_registerName("nine")),
	       ivar_getOffset(class_getInstanceVariable(K, "x")), objc_getClass("Made") == K);
	object_dispose(k);
	objc_setAssociatedObject(s, "key", [[Dies new] autorelease], OBJC_ASSOCIATION_RETAIN);
	id w = nil; objc_initWeak(&w, s);
	id o = [Dies new]; [o retain]; printf("rc %lu\n", (unsigned long)[o retainCount]); [o release]; [o release];
	printf("loads %d deallocs %d weak %d\n", loads, deallocs, objc_loadWeak(&w) == s);
	[s release];
	objc_autoreleasePoolPop(pool);
	printf("after pool deallocs %d weak %d\n", deallocs, objc_loadWeak(&w) == nil);
	IMP blk = imp_implementationWithBlock(^int(id self) { (void)self; return 77; });
	Method greet = class_getInstanceMethod([Base class], @selector(greet)), other = class_getInstanceMethod([Base class], @selector(other));
	Base *b = [Base new];
	printf("hook api %d\n", _objc_setHook_methodSetImplementation != NULL);
	if (_objc_setHook_methodSetImplementation) {
		hook_t old = (hook_t)1; uint64_t c0 = objc_debug_methodSetImplementationCallCount;
		_objc_setHook_methodSetImplementation(hook, &old); printf("old hook nil %d\n", old == NULL);
		method_setImplementation(greet, blk); printf("block %d\n", [b greet]);
		method_exchangeImplementations(greet, other); printf("swap %d %d\n", [b greet], [b other]);
		class_replaceMethod([Base class], @selector(greet), (IMP)nine, "i@:"); printf("replaced %d\n", [b greet]);
		class_replaceMethod([Base class], sel_registerName("fresh"), (IMP)nine, "i@:"); printf("fresh added (no hook line above)\n");
		printf("count %llu\n", objc_debug_methodSetImplementationCallCount - c0);
	}
	int total = objc_getClassList(NULL, 0); printf("many classes %d\n", total > 10);
	@try { @throw [Dies new]; } @catch (Dies *e) { printf("caught %s\n", class_getName([e class])); }
	@try { @throw [Base new]; } @catch (id e) { printf("caught id %s\n", object_getClassName(e)); }
	printf("done\n");
	return 0;
}
