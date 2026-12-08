#ifndef POCKET_ICU_UCSDET_H
#define POCKET_ICU_UCSDET_H
#include "unicode/utypes.h"
/* Charset detection is not part of what Apple lets an app call in the system's ICU: these names are
   answered by pocket_icu.m (Foundation's own detection) inside the core instead. */
#define ucsdet_open pocket_ucsdet_open
#define ucsdet_close pocket_ucsdet_close
#define ucsdet_setText pocket_ucsdet_setText
#define ucsdet_detectAll pocket_ucsdet_detectAll
#define ucsdet_getConfidence pocket_ucsdet_getConfidence
#define ucsdet_getName pocket_ucsdet_getName
struct UCharsetDetector;
typedef struct UCharsetDetector UCharsetDetector;
struct UCharsetMatch;
typedef struct UCharsetMatch UCharsetMatch;
POCKET_ICU_C UCharsetDetector *ucsdet_open(UErrorCode *status);
POCKET_ICU_C void ucsdet_close(UCharsetDetector *ucsd);
POCKET_ICU_C void ucsdet_setText(UCharsetDetector *ucsd, const char *textIn, int32_t len, UErrorCode *status);
POCKET_ICU_C const UCharsetMatch **ucsdet_detectAll(UCharsetDetector *ucsd, int32_t *matchesFound, UErrorCode *status);
POCKET_ICU_C int32_t ucsdet_getConfidence(const UCharsetMatch *ucsm, UErrorCode *status);
POCKET_ICU_C const char *ucsdet_getName(const UCharsetMatch *ucsm, UErrorCode *status);
#endif
