/* SPDX-License-Identifier: BSD-2-Clause
 * pearOS: the open tree's <execinfo.h> has no extern "C"; without it backtrace() is linked under a C++ name. */
#ifndef PEAR_EXECINFO_H
#define PEAR_EXECINFO_H
#ifdef __cplusplus
extern "C" {
#endif
#include_next <execinfo.h>
#ifdef __cplusplus
}
#endif
#endif
