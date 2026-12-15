/* SPDX-License-Identifier: BSD-2-Clause
 * pearOS: os/feature_private.h is not in Apple's open sources.  pearOS has no FeatureFlags, so every flag takes its default ("off" for _simple). */
#ifndef PEAR_OS_FEATURE_PRIVATE_H
#define PEAR_OS_FEATURE_PRIVATE_H
#define os_feature_enabled(domain, feature) (0)
#define os_feature_enabled_simple(domain, feature, dflt) (dflt)
#endif
