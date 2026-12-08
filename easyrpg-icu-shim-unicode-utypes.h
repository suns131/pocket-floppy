/* The few ICU declarations liblcf needs, for the ICU the system already has (libicucore, linked with
   -licucore). Apple ships the library on iOS and macOS but not its headers. Names are unsuffixed there. */
#ifndef POCKET_ICU_UTYPES_H
#define POCKET_ICU_UTYPES_H
#include <stdint.h>
#ifdef __cplusplus
#define POCKET_ICU_C extern "C"
typedef char16_t UChar;
#else
#define POCKET_ICU_C
typedef uint16_t UChar;
#endif
typedef int8_t UBool;
typedef enum UErrorCode {
    U_USING_DEFAULT_WARNING = -127,
    U_STRING_NOT_TERMINATED_WARNING = -124,
    U_ZERO_ERROR = 0,
    U_ILLEGAL_ARGUMENT_ERROR = 1,
    U_INVALID_CHAR_FOUND = 10,
    U_BUFFER_OVERFLOW_ERROR = 15
} UErrorCode;
#define U_SUCCESS(x) ((x) <= U_ZERO_ERROR)
#define U_FAILURE(x) ((x) > U_ZERO_ERROR)
POCKET_ICU_C const char *u_errorName(UErrorCode code);
#endif
