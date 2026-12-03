#import <dlfcn.h>
#import <notify.h>
#import <objc/message.h>
#import "lock-actions.h"
#import "lock-private.h"
#import "shared.h"
#import "trace.h"
#define RF_LOCK_DISMISS_DELAY 0.12
#define RF_LOCK_PASSCODE_DELAY 0.5
#define RF_LOCK_VERIFY_DELAY 0.5
#define RF_LOCK_RESTORE_DELAY 1.5
#define RF_LOCK_PRESENT_DELAY 0.4
#define RF_LOCK_PRIME_DELAY 4.0
#define RF_LOCK_POLICY_OWNER_AUTHENTICATION 2
#define RF_LOCK_ERROR_PASSCODE_NOT_SET (-5)
#define RF_LOCK_BLANKED_NOTIFICATION "com.apple.springboard.hasBlankedScreen"
static NSArray<UIWindow *> *RFLockHiddenWindows;
static NSInteger RFLockPasscodeState = -1;
static BOOL RFLockUnlockPending;
static NSUInteger RFLockUnlockToken;
id RFLockSharedObject(NSString *className) {
    Class cls = NSClassFromString(className);
    if (!cls || ![cls respondsToSelector:@selector(sharedInstance)]) return nil;
    return [(Class<RFLockSharedClass>)cls sharedInstance];
}
static void RFLockAfter(NSTimeInterval delay, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}
static BOOL RFLockScreenBlanked(void) {
    static int token = 0;
    static BOOL registered = NO;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        registered = notify_register_check(RF_LOCK_BLANKED_NOTIFICATION, &token) == NOTIFY_STATUS_OK;
    });
    if (!registered) return YES;
    uint64_t state = 0;
    notify_get_state(token, &state);
    return state != 0;
}
static BOOL RFLockEvaluatePasscode(void) {
    dlopen("/System/Library/Frameworks/LocalAuthentication.framework/LocalAuthentication", RTLD_LAZY);
    Class cls = NSClassFromString(@"LAContext");
    SEL selector = NSSelectorFromString(@"canEvaluatePolicy:error:");
    if (!cls) return YES;
    id context = [[cls alloc] init];
    if (![context respondsToSelector:selector]) return YES;
    NSError *error = nil;
    BOOL available = ((BOOL (*)(id, SEL, NSInteger, NSError **))objc_msgSend)(context, selector, RF_LOCK_POLICY_OWNER_AUTHENTICATION, &error);
    if (available) return YES;
    return error.code != RF_LOCK_ERROR_PASSCODE_NOT_SET;
}
static void RFLockRefreshPasscode(void) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        BOOL set = RFLockEvaluatePasscode();
        dispatch_async(dispatch_get_main_queue(), ^{
            RFLockPasscodeState = set ? 1 : 0;
        });
    });
}
static BOOL RFLockPasscodeSet(void) {
    if (RFLockPasscodeState < 0) RFLockPasscodeState = RFLockEvaluatePasscode() ? 1 : 0;
    return RFLockPasscodeState != 0;
}
static BOOL RFLockPressButton(void) {
    id<RFLockApplication> application = (id<RFLockApplication>)UIApplication.sharedApplication;
    if (![application respondsToSelector:@selector(_simulateLockButtonPress)]) return NO;
    [application _simulateLockButtonPress];
    return YES;
}
static BOOL RFLockIsLocked(id<RFLockManager> manager) {
    if (![manager respondsToSelector:@selector(isUILocked)]) return YES;
    return [manager isUILocked];
}
static void RFLockHideSheet(void) {
    NSMutableArray<UIWindow *> *hidden = [NSMutableArray array];
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        if (![NSStringFromClass(window.class) containsString:@"CoverSheet"]) continue;
        window.alpha = 0;
        [hidden addObject:window];
    }
    RFLockHiddenWindows = hidden;
    RFTrace("lock action unlock hide windows=%lu", (unsigned long)hidden.count);
}
static void RFLockShowSheet(void) {
    for (UIWindow *window in RFLockHiddenWindows) window.alpha = 1;
    RFLockHiddenWindows = nil;
}
static void RFLockTurnOnScreen(void) {
    if (!RFLockScreenBlanked()) return;
    if (RFLockPressButton()) {
        RFTrace("lock action screen on (button)");
        return;
    }
    id<RFLockBacklight> backlight = RFLockSharedObject(@"SBBacklightController");
    if (![backlight respondsToSelector:@selector(turnOnScreenFullyWithBacklightSource:)]) {
        RFTrace("lock action screen on unavailable");
        return;
    }
    [backlight turnOnScreenFullyWithBacklightSource:1];
    RFTrace("lock action screen on (backlight)");
}
static BOOL RFLockDismissSheet(BOOL presented, BOOL animated) {
    id<RFLockCoverSheet> sheet = RFLockSharedObject(@"SBCoverSheetPresentationManager");
    if (![sheet respondsToSelector:@selector(setCoverSheetPresented:animated:withCompletion:)]) return NO;
    [sheet setCoverSheetPresented:presented animated:animated withCompletion:nil];
    return YES;
}
static void RFLockRequestUnlock(id<RFLockManager> manager) {
    if (![manager respondsToSelector:@selector(unlockUIFromSource:withOptions:)]) {
        RFTrace("lock action unlock unavailable");
        return;
    }
    [manager unlockUIFromSource:6 withOptions:nil];
    RFTrace("lock action unlock requested");
}
static void RFLockFinishUnlock(BOOL final) {
    if (!RFLockUnlockPending) return;
    id<RFLockManager> manager = RFLockSharedObject(@"SBLockScreenManager");
    if (!RFLockIsLocked(manager)) {
        if (!final) return;
        RFLockUnlockPending = NO;
        RFTrace("lock action unlock skipped, not locked");
        RFLockShowSheet();
        return;
    }
    RFLockUnlockPending = NO;
    if (!RFLockDismissSheet(NO, NO)) RFTrace("lock action unlock sheet unavailable");
    RFTrace("lock action unlock sheet dismissed (%s)", final ? "timer" : "event");
    RFLockAfter(RF_LOCK_VERIFY_DELAY, ^{
        BOOL locked = RFLockIsLocked(manager);
        RFTrace("lock action unlock result locked=%d", locked);
        RFLockShowSheet();
        if (locked) RFLockRequestUnlock(manager);
    });
}
static void RFLockUnlockByButton(void) {
    RFLockHideSheet();
    RFLockAfter(RF_LOCK_RESTORE_DELAY, ^{
        RFLockShowSheet();
    });
    RFLockUnlockPending = YES;
    NSUInteger token = ++RFLockUnlockToken;
    RFLockTurnOnScreen();
    RFLockAfter(RF_LOCK_DISMISS_DELAY, ^{
        if (token == RFLockUnlockToken) RFLockFinishUnlock(YES);
    });
}
static void RFLockUnlock(void) {
    BOOL passcode = RFLockPasscodeSet();
    RFTrace("lock action unlock passcode=%d", passcode);
    RFLockRefreshPasscode();
    if (passcode) {
        RFLockTurnOnScreen();
        RFLockAfter(RF_LOCK_PASSCODE_DELAY, ^{
            id<RFLockManager> manager = RFLockSharedObject(@"SBLockScreenManager");
            if (RFLockIsLocked(manager)) RFLockRequestUnlock(manager);
        });
        return;
    }
    RFLockUnlockByButton();
}
static void RFLockControlCenter(void) {
    RFLockTurnOnScreen();
    RFLockAfter(RF_LOCK_PRESENT_DELAY, ^{
        id<RFLockControlCenter> center = RFLockSharedObject(@"SBControlCenterController");
        if (![center respondsToSelector:@selector(presentAnimated:)]) {
            RFTrace("lock action control center unavailable");
            return;
        }
        [center presentAnimated:YES];
        RFTrace("lock action control center");
    });
}
static void RFLockNotifications(void) {
    RFLockTurnOnScreen();
    RFLockAfter(RF_LOCK_PRESENT_DELAY, ^{
        if (!RFLockDismissSheet(YES, YES)) {
            RFTrace("lock action notifications unavailable");
            return;
        }
        RFTrace("lock action notifications");
    });
}
void RFLockPerform(RFLockAction action) {
    switch (action) {
        case RFLockActionScreenOn:
            RFLockTurnOnScreen();
            break;
        case RFLockActionUnlock:
            RFLockUnlock();
            break;
        case RFLockActionControlCenter:
            RFLockControlCenter();
            break;
        case RFLockActionNotifications:
            RFLockNotifications();
            break;
        case RFLockActionNone:
            break;
    }
}
void RFLockDevice(void) {
    if (!RFLockPressButton()) RFTrace("lock device unavailable");
}
__attribute__((constructor)) static void RFLockActionsInit(void) {
    if (!RFIsSpringBoard()) return;
    int token = 0;
    notify_register_dispatch(RF_LOCK_BLANKED_NOTIFICATION, &token, dispatch_get_main_queue(), ^(int value) {
        uint64_t state = 0;
        notify_get_state(value, &state);
        if (state == 0) RFLockFinishUnlock(NO);
    });
    RFLockAfter(RF_LOCK_PRIME_DELAY, ^{
        RFLockRefreshPasscode();
    });
}
