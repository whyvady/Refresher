#import "lock-config.h"
#import "shared.h"

static NSInteger RFLockInteger(NSString *key, NSInteger fallback) {
    id value = RFPreference(key);
    return [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : fallback;
}

static RFLockAction RFLockActionNamed(NSString *key, RFLockAction fallback) {
    id value = RFPreference(key);
    if (![value isKindOfClass:NSString.class]) return fallback;
    NSArray *names = @[@"None", @"Turn On Screen", @"Unlock Device", @"Show Control Center", @"Show Notification Center"];
    NSUInteger index = [names indexOfObject:value];
    return index == NSNotFound ? fallback : (RFLockAction)index;
}

BOOL RFLockEnabled(void) {
    return RFBoolPreference(@"lockEnabled", NO);
}

RFLockAction RFLockSingleTapAction(void) {
    return RFLockActionNamed(@"lockSingleTap", RFLockActionScreenOn);
}

RFLockAction RFLockDoubleTapAction(void) {
    return RFLockActionNamed(@"lockDoubleTap", RFLockActionUnlock);
}

RFLockAction RFLockSwipeUpAction(void) {
    return RFLockActionNamed(@"lockSwipeUp", RFLockActionControlCenter);
}

RFLockAction RFLockSwipeDownAction(void) {
    return RFLockActionNamed(@"lockSwipeDown", RFLockActionNotifications);
}

BOOL RFLockHasScreenOffActions(void) {
    return RFLockSingleTapAction() != RFLockActionNone
        || RFLockDoubleTapAction() != RFLockActionNone
        || RFLockSwipeUpAction() != RFLockActionNone
        || RFLockSwipeDownAction() != RFLockActionNone;
}

BOOL RFLockDoubleTapHome(void) {
    return RFBoolPreference(@"lockDoubleTapHome", NO);
}

BOOL RFLockDoubleTapLockScreen(void) {
    return RFBoolPreference(@"lockDoubleTapLock", YES);
}

NSInteger RFLockIdleMinutes(void) {
    return RFLockInteger(@"lockIdle", 5);
}

BOOL RFLockStayAwakeCharging(void) {
    return RFBoolPreference(@"lockCharging", NO);
}

BOOL RFLockSleepEnabled(void) {
    return RFBoolPreference(@"lockSleepEnabled", NO);
}

NSInteger RFLockSleepFrom(void) {
    return RFLockInteger(@"lockSleepFrom", 23);
}

NSInteger RFLockSleepTo(void) {
    return RFLockInteger(@"lockSleepTo", 7);
}
