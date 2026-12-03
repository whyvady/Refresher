#import <UIKit/UIKit.h>
#import <notify.h>
#import "shared.h"
#import "trace.h"
#import "lock-config.h"
#import "lock-touch.h"

#define RF_LOCK_BLANKED_NOTIFICATION "com.apple.springboard.hasBlankedScreen"
#define RF_LOCK_START_DELAY 3.0

static BOOL RFLockBlanked;
static NSDate *RFLockBlankedDate;
static NSTimer *RFLockTimer;

static void RFLockEvaluate(void);

static NSInteger RFLockMinuteOfDay(NSDate *date) {
    NSDateComponents *components = [NSCalendar.currentCalendar components:NSCalendarUnitHour | NSCalendarUnitMinute fromDate:date];
    return components.hour * 60 + components.minute;
}

static BOOL RFLockInSleepHours(NSDate *date) {
    if (!RFLockSleepEnabled()) return NO;
    NSInteger from = RFLockSleepFrom() * 60;
    NSInteger to = RFLockSleepTo() * 60;
    NSInteger now = RFLockMinuteOfDay(date);
    if (from == to) return NO;
    return from < to ? (now >= from && now < to) : (now >= from || now < to);
}

static BOOL RFLockCharging(void) {
    UIDeviceBatteryState state = UIDevice.currentDevice.batteryState;
    return state == UIDeviceBatteryStateCharging || state == UIDeviceBatteryStateFull;
}

static BOOL RFLockWantsListening(void) {
    if (!RFLockBlanked || !RFLockEnabled() || !RFLockHasScreenOffActions()) return NO;
    if (NSProcessInfo.processInfo.lowPowerModeEnabled) return NO;
    if (RFLockInSleepHours([NSDate date])) return NO;
    if (RFLockStayAwakeCharging() && RFLockCharging()) return YES;
    NSInteger minutes = RFLockIdleMinutes();
    if (minutes <= 0) return YES;
    return -[RFLockBlankedDate timeIntervalSinceNow] < minutes * 60.0;
}

static NSDate *RFLockNextDate(void) {
    if (!RFLockBlanked || !RFLockEnabled()) return nil;
    NSDate *now = [NSDate date];
    NSDate *next = nil;
    NSInteger minutes = RFLockIdleMinutes();
    if (minutes > 0 && !(RFLockStayAwakeCharging() && RFLockCharging())) {
        NSDate *expiry = [RFLockBlankedDate dateByAddingTimeInterval:minutes * 60.0];
        if ([expiry timeIntervalSinceDate:now] > 0) next = expiry;
    }
    if (RFLockSleepEnabled() && RFLockSleepFrom() != RFLockSleepTo()) {
        NSArray *hours = @[@(RFLockSleepFrom()), @(RFLockSleepTo())];
        for (NSNumber *hour in hours) {
            NSDate *boundary = [NSCalendar.currentCalendar nextDateAfterDate:now matchingHour:hour.integerValue minute:0 second:0 options:NSCalendarMatchNextTime];
            if (boundary && (!next || [boundary compare:next] == NSOrderedAscending)) next = boundary;
        }
    }
    return next;
}

static void RFLockSchedule(void) {
    [RFLockTimer invalidate];
    RFLockTimer = nil;
    NSDate *next = RFLockNextDate();
    if (!next) return;
    RFLockTimer = [[NSTimer alloc] initWithFireDate:next interval:0 repeats:NO block:^(NSTimer *timer) {
        RFLockTimer = nil;
        RFLockEvaluate();
    }];
    RFLockTimer.tolerance = 1.0;
    [NSRunLoop.mainRunLoop addTimer:RFLockTimer forMode:NSRunLoopCommonModes];
}

static void RFLockEvaluate(void) {
    BOOL wants = RFLockWantsListening();
    if (wants) {
        RFLockTouchStart();
    } else {
        RFLockTouchStop();
    }
    RFTrace("lock evaluate blanked=%d listening=%d", RFLockBlanked, wants);
    RFLockSchedule();
}

static void RFLockSetBlanked(BOOL blanked) {
    if (blanked && !RFLockBlanked) RFLockBlankedDate = [NSDate date];
    RFLockBlanked = blanked;
    RFLockEvaluate();
}

static void RFLockStart(void) {
    UIDevice.currentDevice.batteryMonitoringEnabled = YES;
    int token = 0;
    notify_register_dispatch(RF_LOCK_BLANKED_NOTIFICATION, &token, dispatch_get_main_queue(), ^(int value) {
        uint64_t state = 0;
        notify_get_state(value, &state);
        RFTrace("lock blanked state=%llu", state);
        RFLockSetBlanked(state != 0);
    });
    uint64_t state = 0;
    notify_get_state(token, &state);
    RFLockBlankedDate = [NSDate date];
    RFLockBlanked = state != 0;
    if (!RFLockBlanked) RFLockTouchModeRecover();
    [NSNotificationCenter.defaultCenter addObserverForName:UIDeviceBatteryStateDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
        RFLockEvaluate();
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:NSProcessInfoPowerStateDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
        RFLockEvaluate();
    }];
    int reloadToken = 0;
    notify_register_dispatch(RF_RELOAD_NOTIFICATION.UTF8String, &reloadToken, dispatch_get_main_queue(), ^(int value) {
        CFPreferencesAppSynchronize(RF_PREFS_DOMAIN);
        RFTrace("lock reload enabled=%d", RFLockEnabled());
        RFLockEvaluate();
    });
    RFLockEvaluate();
}

__attribute__((constructor)) static void RFLockInit(void) {
    if (!RFIsSpringBoard()) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(RF_LOCK_START_DELAY * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        RFLockStart();
    });
}
