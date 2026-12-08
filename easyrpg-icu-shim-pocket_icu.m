// What liblcf asks of ICU for guessing a game's text encoding and for normalizing file names, answered with
// Apple's public APIs. The system's own ICU has these functions too, but an app may not call them (App Store
// Connect refuses the build: "Non-public API usage ... ucsdet_open, unorm2_getNFKCInstance").
#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>
#include "unicode/ucsdet.h"
#include "unicode/normalizer2.h"

struct UCharsetMatch { char name[32]; int32_t confidence; };
struct UCharsetDetector { char *text; int32_t length; struct UCharsetMatch match; const UCharsetMatch *matches[1]; };

UCharsetDetector *pocket_ucsdet_open(UErrorCode *status) {
    if (status && U_FAILURE(*status)) return NULL;
    return calloc(1, sizeof(UCharsetDetector));
}

void pocket_ucsdet_close(UCharsetDetector *detector) {
    if (!detector) return;
    free(detector->text);
    free(detector);
}

void pocket_ucsdet_setText(UCharsetDetector *detector, const char *text, int32_t length, UErrorCode *status) {
    if (!detector || (status && U_FAILURE(*status))) return;
    if (length < 0) length = text ? (int32_t)strlen(text) : 0;
    free(detector->text);
    detector->text = malloc(length > 0 ? (size_t)length : 1);
    if (length > 0) memcpy(detector->text, text, (size_t)length);
    detector->length = length;
}

static NSStringEncoding cf(CFStringEncoding encoding) { return CFStringConvertEncodingToNSStringEncoding(encoding); }

// The encodings RPG Maker 2000 / 2003 games were made in, by the names liblcf knows.
const UCharsetMatch **pocket_ucsdet_detectAll(UCharsetDetector *detector, int32_t *found, UErrorCode *status) {
    if (found) *found = 0;
    if (!detector || detector->length <= 0 || (status && U_FAILURE(*status))) return NULL;
    @autoreleasepool {
        NSData *data = [NSData dataWithBytesNoCopy:detector->text length:(NSUInteger)detector->length freeWhenDone:NO];
        NSArray *suggested = @[@(NSUTF8StringEncoding), @(NSShiftJISStringEncoding), @(cf(kCFStringEncodingGB_18030_2000)),
                               @(cf(kCFStringEncodingBig5)), @(cf(kCFStringEncodingEUC_KR)), @(NSWindowsCP1252StringEncoding)];
        NSString *converted = nil;
        BOOL lossy = NO;
        NSStringEncoding encoding = [NSString stringEncodingForData:data
                                                    encodingOptions:@{NSStringEncodingDetectionSuggestedEncodingsKey: suggested,
                                                                      NSStringEncodingDetectionUseOnlySuggestedEncodingsKey: @YES}
                                                    convertedString:&converted
                                                usedLossyConversion:&lossy];
        const char *name = NULL;
        if (encoding == NSUTF8StringEncoding) name = "UTF-8";
        else if (encoding == NSShiftJISStringEncoding) name = "Shift_JIS";
        else if (encoding == cf(kCFStringEncodingGB_18030_2000)) name = "GB18030";
        else if (encoding == cf(kCFStringEncodingBig5)) name = "Big5";
        else if (encoding == cf(kCFStringEncodingEUC_KR)) name = "EUC-KR";
        else if (encoding == NSWindowsCP1252StringEncoding) name = "windows-1252";
        if (!name) return NULL;
        snprintf(detector->match.name, sizeof detector->match.name, "%s", name);
        detector->match.confidence = lossy ? 20 : 80;
        detector->matches[0] = &detector->match;
        if (found) *found = 1;
        return detector->matches;
    }
}

int32_t pocket_ucsdet_getConfidence(const UCharsetMatch *match, UErrorCode *status) {
    (void)status;
    return match ? match->confidence : 0;
}

const char *pocket_ucsdet_getName(const UCharsetMatch *match, UErrorCode *status) {
    (void)status;
    return match ? match->name : "";
}

struct UNormalizer2 { int form; };
static const struct UNormalizer2 nfkc = {1};

const UNormalizer2 *pocket_unorm2_getNFKCInstance(UErrorCode *status) {
    (void)status;
    return &nfkc;
}

int32_t pocket_unorm2_normalize(const UNormalizer2 *normalizer, const UChar *source, int32_t length, UChar *destination, int32_t capacity, UErrorCode *status) {
    (void)normalizer;
    if (status && U_FAILURE(*status)) return 0;
    if (!source) { if (status) *status = U_ILLEGAL_ARGUMENT_ERROR; return 0; }
    if (length < 0) { length = 0; while (source[length]) length++; }
    CFMutableStringRef text = CFStringCreateMutable(kCFAllocatorDefault, 0);
    CFStringAppendCharacters(text, (const UniChar *)source, length);
    CFStringNormalize(text, kCFStringNormalizationFormKC);
    CFIndex size = CFStringGetLength(text);
    if (size > capacity || !destination) {
        if (status) *status = U_BUFFER_OVERFLOW_ERROR;
    } else {
        CFStringGetCharacters(text, CFRangeMake(0, size), (UniChar *)destination);
        if (size < capacity) destination[size] = 0;
        else if (status) *status = U_STRING_NOT_TERMINATED_WARNING;
    }
    CFRelease(text);
    return (int32_t)size;
}
