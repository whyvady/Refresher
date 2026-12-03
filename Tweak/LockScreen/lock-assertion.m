#import "lock-assertion.h"
#import "trace.h"
#import <dlfcn.h>

#define RF_ASSERTION_LEVEL_ON 255
#define RF_ASSERTION_COUNT 2

typedef int (*RFAssertionCreate)(CFStringRef type, uint32_t level, CFStringRef name, uint32_t *identifier);
typedef int (*RFAssertionRelease)(uint32_t identifier);

static NSString *const RFLockAssertionTypes[RF_ASSERTION_COUNT] = {@"NoIdleSleepAssertion", @"PreventUserIdleSystemSleep"};
static uint32_t RFLockAssertionIdentifiers[RF_ASSERTION_COUNT];
static RFAssertionCreate RFAssertionCreateFunction;
static RFAssertionRelease RFAssertionReleaseFunction;
static BOOL RFLockAssertionHeld;

static BOOL RFLockAssertionLoad(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
        if (!handle) return;
        RFAssertionCreateFunction = (RFAssertionCreate)dlsym(handle, "IOPMAssertionCreateWithName");
        RFAssertionReleaseFunction = (RFAssertionRelease)dlsym(handle, "IOPMAssertionRelease");
    });
    return RFAssertionCreateFunction && RFAssertionReleaseFunction;
}

void RFLockAssertionHold(void) {
    if (RFLockAssertionHeld || !RFLockAssertionLoad()) return;
    RFLockAssertionHeld = YES;
    for (int index = 0; index < RF_ASSERTION_COUNT; index++) {
        uint32_t identifier = 0;
        int result = RFAssertionCreateFunction((__bridge CFStringRef)RFLockAssertionTypes[index], RF_ASSERTION_LEVEL_ON, CFSTR("Refresher Lock Screen"), &identifier);
        RFLockAssertionIdentifiers[index] = result == 0 ? identifier : 0;
        RFTrace("lock assertion hold %s result=%d", RFLockAssertionTypes[index].UTF8String, result);
    }
}

void RFLockAssertionDrop(void) {
    if (!RFLockAssertionHeld) return;
    RFLockAssertionHeld = NO;
    for (int index = 0; index < RF_ASSERTION_COUNT; index++) {
        if (RFLockAssertionIdentifiers[index]) RFAssertionReleaseFunction(RFLockAssertionIdentifiers[index]);
        RFLockAssertionIdentifiers[index] = 0;
    }
    RFTrace("lock assertion dropped");
}
