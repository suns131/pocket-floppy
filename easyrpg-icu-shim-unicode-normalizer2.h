#ifndef POCKET_ICU_NORMALIZER2_H
#define POCKET_ICU_NORMALIZER2_H
#include "unicode/utypes.h"
/* Normalization is answered by pocket_icu.m (CoreFoundation's CFStringNormalize), not the system's ICU. */
#define unorm2_getNFKCInstance pocket_unorm2_getNFKCInstance
#define unorm2_normalize pocket_unorm2_normalize
struct UNormalizer2;
typedef struct UNormalizer2 UNormalizer2;
POCKET_ICU_C const UNormalizer2 *unorm2_getNFKCInstance(UErrorCode *pErrorCode);
POCKET_ICU_C int32_t unorm2_normalize(const UNormalizer2 *norm2, const UChar *src, int32_t length, UChar *dest, int32_t capacity, UErrorCode *pErrorCode);
#endif
