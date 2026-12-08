#ifndef POCKET_ICU_UCNV_H
#define POCKET_ICU_UCNV_H
#include "unicode/utypes.h"
struct UConverter;
typedef struct UConverter UConverter;
POCKET_ICU_C UConverter *ucnv_open(const char *converterName, UErrorCode *err);
POCKET_ICU_C void ucnv_close(UConverter *converter);
POCKET_ICU_C int ucnv_compareNames(const char *name1, const char *name2);
POCKET_ICU_C void ucnv_convertEx(UConverter *targetCnv, UConverter *sourceCnv, char **target, const char *targetLimit,
    const char **source, const char *sourceLimit, UChar *pivotStart, UChar **pivotSource, UChar **pivotTarget,
    const UChar *pivotLimit, UBool reset, UBool flush, UErrorCode *pErrorCode);
#endif
