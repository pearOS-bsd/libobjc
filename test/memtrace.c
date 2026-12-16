// SPDX-License-Identifier: BSD-2-Clause
// DYLD_INSERT_LIBRARIES helper: remembers every live malloc block with its backtrace, prints the unfreed ones of size N when memtrace_dump() is called.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <execinfo.h>
#include <dlfcn.h>
#include <malloc/malloc.h>
#include <os/lock.h>
#define MAXB 200000
struct ent { void *p; size_t n; void *bt[8]; int nb; };
static struct ent tab[MAXB]; static int cnt; static os_unfair_lock lk = OS_UNFAIR_LOCK_INIT; static __thread int in;
static __thread void *obt[8]; static __thread int onb;
static void rec(void *p, size_t n) {
	if (!p) return;
	struct ent e = { p, n, {0}, 0 };
	if (in) { memcpy(e.bt, obt, sizeof obt); e.nb = onb; e.n = n | ((size_t)1 << 40); }
	else { in = 1; e.nb = backtrace(e.bt, 8); memcpy(obt, e.bt, sizeof obt); onb = e.nb; }
	os_unfair_lock_lock(&lk); if (cnt < MAXB) tab[cnt++] = e; os_unfair_lock_unlock(&lk); if (!(e.n >> 40)) in = 0;
}
static void unrec(void *p) {
	if (!p) return; os_unfair_lock_lock(&lk);
	for (int i = cnt - 1; i >= 0; i--) if (tab[i].p == p) { tab[i] = tab[--cnt]; break; }
	os_unfair_lock_unlock(&lk);
}
static void *my_malloc(size_t n) { void *p = malloc(n); rec(p, n); return p; }
static void *my_calloc(size_t a, size_t b) { void *p = calloc(a, b); rec(p, a * b); return p; }
static void *my_realloc(void *o, size_t n) { void *p = realloc(o, n); if (p) { unrec(o); rec(p, n); } return p; }
static void my_free(void *p) { unrec(p); free(p); }
static void *my_valloc(size_t n) { void *p = valloc(n); rec(p, n); return p; }
static int my_pm(void **r, size_t a, size_t n) { int e = posix_memalign(r, a, n); if (!e) rec(*r, n); return e; }
#define INTERPOSE(n) __attribute__((used)) static struct { void *r, *o; } ip_##n __attribute__((section("__DATA,__interpose"))) = { (void *)my_##n, (void *)n }
INTERPOSE(malloc); INTERPOSE(calloc); INTERPOSE(realloc); INTERPOSE(free); INTERPOSE(valloc);
__attribute__((used)) static struct { void *r, *o; } ip_pm __attribute__((section("__DATA,__interpose"))) = { (void *)my_pm, (void *)posix_memalign };
static void *my_zmalloc(malloc_zone_t *z, size_t n) { void *p = malloc_zone_malloc(z, n); rec(p, n); return p; }
static void *my_zcalloc(malloc_zone_t *z, size_t a, size_t b) { void *p = malloc_zone_calloc(z, a, b); rec(p, a * b); return p; }
static void *my_zrealloc(malloc_zone_t *z, void *o, size_t n) { void *p = malloc_zone_realloc(z, o, n); if (p) { unrec(o); rec(p, n); } return p; }
static void my_zfree(malloc_zone_t *z, void *p) { unrec(p); malloc_zone_free(z, p); }
static char *my_strdup(const char *s) { char *p = strdup(s); rec(p, strlen(s) + 1); return p; }
static char *my_strndup(const char *s, size_t n) { char *p = strndup(s, n); rec(p, strlen(p) + 1); return p; }
INTERPOSE(strdup); INTERPOSE(strndup);
#define IP2(a,b) __attribute__((used)) static struct { void *r, *o; } ip2_##b __attribute__((section("__DATA,__interpose"))) = { (void *)a, (void *)b }
IP2(my_zmalloc, malloc_zone_malloc); IP2(my_zcalloc, malloc_zone_calloc); IP2(my_zrealloc, malloc_zone_realloc); IP2(my_zfree, malloc_zone_free);
void memtrace_dump(size_t only) {
	in = 1; os_unfair_lock_lock(&lk); int c = cnt, total = 0;
	for (int i = 0; i < c; i++) { if (only && tab[i].n != only) continue; total++;
		fprintf(stderr, "LIVE %p %zu:", tab[i].p, tab[i].n);
		for (int k = 1; k < tab[i].nb; k++) { Dl_info d; if (dladdr(tab[i].bt[k], &d)) fprintf(stderr, " %s`%s+%ld", d.dli_fname ? strrchr(d.dli_fname, '/') + 1 : "?", d.dli_sname ? d.dli_sname : "?", (long)((char *)tab[i].bt[k] - (char *)d.dli_saddr)); }
		fprintf(stderr, "\n"); }
	fprintf(stderr, "live total %d (of %d)\n", total, c); os_unfair_lock_unlock(&lk); in = 0;
}
void memtrace_find(void *a) {
	in = 1; os_unfair_lock_lock(&lk); fprintf(stderr, "find %p of %d tracked\n", a, cnt);
	for (int i = 0; i < cnt; i++) if (tab[i].p == a) { fprintf(stderr, "FOUND %p %zu nested=%d:\n", a, tab[i].n & 0xffffffffff, (int)(tab[i].n >> 40));
		for (int k = 1; k < tab[i].nb; k++) { Dl_info d; if (dladdr(tab[i].bt[k], &d)) fprintf(stderr, "   %s`%s+%ld\n", d.dli_fname ? strrchr(d.dli_fname, '/') + 1 : "?", d.dli_sname ? d.dli_sname : "?", (long)((char *)tab[i].bt[k] - (char *)d.dli_saddr)); } }
	os_unfair_lock_unlock(&lk); in = 0;
}
