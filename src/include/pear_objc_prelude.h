/* SPDX-License-Identifier: BSD-2-Clause
 * pearOS: what Apple's internal SDK defines and the open header tree does not; included before every C++ file of objc4. */
#ifndef PEAR_OBJC_PRELUDE_H
#define PEAR_OBJC_PRELUDE_H
#if !__has_feature(ptrauth_calls)
#include <ptrauth.h>
/* qualifiers that only mean something on arm64e */
#ifndef __ptrauth_objc_method_list_imp
#define __ptrauth_objc_method_list_imp
#endif
#define __ptrauth_objc_sel
#ifndef __ptrauth_cxx_vtable_pointer
#define __ptrauth_cxx_vtable_pointer
#endif
#define __ptrauth_objc_method_list_pointer
#define __ptrauth_restricted_intptr(...)
#if !__has_feature(ptrauth_calls) && !defined(ptrauth_function_pointer_type_discriminator)
#define ptrauth_function_pointer_type_discriminator(__type) ((uintptr_t)0)
#endif
#endif
#endif
