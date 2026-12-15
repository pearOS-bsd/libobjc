/* SPDX-License-Identifier: BSD-2-Clause
 * pearOS: <os/bsd.h> is not in the open sources; the one function objc4 calls (exported by libSystem). */
#ifndef PEAR_OS_BSD_H
#define PEAR_OS_BSD_H
#include <stdbool.h>
#include <stddef.h>
#ifdef __cplusplus
extern "C"
#endif
bool os_parse_boot_arg_string(const char *arg, char *value, size_t size);
#endif
