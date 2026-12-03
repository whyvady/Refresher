#import "lock-touch.h"
#import "lock-actions.h"
#import "lock-assertion.h"
#import "trace.h"
#import <dlfcn.h>
#import <math.h>

#define RF_HID_DIGITIZER_TYPE 11
#define RF_HID_FIELD_X 0xB0000
#define RF_HID_FIELD_Y 0xB0001
#define RF_HID_FIELD_RANGE 0xB0009

#define RF_TAP_DISTANCE 0.05
#define RF_TAP_DURATION 0.4
#define RF_TAP_INTERVAL 0.4
#define RF_SINGLE_DELAY 0.3
#define RF_SWIPE_DISTANCE 0.12
#define RF_SWIPE_DURATION 1.0
#define RF_SWIPE_RATIO 1.5
#define RF_SETTLE_DELAY 0.3
#define RF_RELEASE_TIMEOUT 0.25
#define RF_WATCH_INTERVAL 0.05

#define RF_TOUCH_PAGE 13
#define RF_TOUCH_USAGE 4
#define RF_TOUCH_MODE_KEY CFSTR("TouchDetectionMode")
#define RF_TOUCH_MODE_NORMAL 257
#define RF_TOUCH_MODE_ACTIVE 5

typedef void *RFHIDRef;
typedef void (*RFHIDCallback)(void *target, void *refcon, void *service, RFHIDRef event);
typedef RFHIDRef (*RFHIDCreate)(CFAllocatorRef allocator);
typedef void (*RFHIDRegister)(RFHIDRef client, RFHIDCallback callback, void *target, void *refcon);
typedef void (*RFHIDSchedule)(RFHIDRef client, CFRunLoopRef runLoop, CFStringRef mode);
typedef uint32_t (*RFHIDType)(RFHIDRef event);
typedef CFIndex (*RFHIDInteger)(RFHIDRef event, uint32_t field);
typedef double (*RFHIDFloat)(RFHIDRef event, uint32_t field);
typedef CFArrayRef (*RFHIDServices)(RFHIDRef client);
typedef CFTypeRef (*RFHIDCopyProperty)(CFTypeRef service, CFStringRef key);
typedef Boolean (*RFHIDSetProperty)(CFTypeRef service, CFStringRef key, CFTypeRef value);

static const double RFLockModeDelays[] = {0.05, 0.2, 0.6, 1.5, 4.0, 8.0, 15.0, 30.0, 60.0, 120.0};

static RFHIDCreate RFHIDCreateFunction;
static RFHIDRegister RFHIDRegisterFunction;
static RFHIDSchedule RFHIDScheduleFunction;
static RFHIDSchedule RFHIDUnscheduleFunction;
static RFHIDType RFHIDTypeFunction;
static RFHIDInteger RFHIDIntegerFunction;
static RFHIDFloat RFHIDFloatFunction;
static RFHIDServices RFHIDServicesFunction;
static RFHIDCopyProperty RFHIDCopyPropertyFunction;
static RFHIDSetProperty RFHIDSetPropertyFunction;

static RFHIDRef RFLockClient;
static NSTimer *RFLockSingleTimer;
static NSTimer *RFLockWatchdog;
static BOOL RFLockTouching;
static BOOL RFLockModeChanged;
static volatile NSUInteger RFLockGeneration;
static double RFLockStartX;
static double RFLockStartY;
static double RFLockLastX;
static double RFLockLastY;
static CFAbsoluteTime RFLockStartTime;
static CFAbsoluteTime RFLockLastEvent;
static CFAbsoluteTime RFLockLastTap;
static CFAbsoluteTime RFLockClientTime;

static BOOL RFHIDLoad(void) {
    static BOOL loaded;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
        if (!handle) return;
        RFHIDCreateFunction = (RFHIDCreate)dlsym(handle, "IOHIDEventSystemClientCreate");
        RFHIDRegisterFunction = (RFHIDRegister)dlsym(handle, "IOHIDEventSystemClientRegisterEventCallback");
        RFHIDScheduleFunction = (RFHIDSchedule)dlsym(handle, "IOHIDEventSystemClientScheduleWithRunLoop");
        RFHIDUnscheduleFunction = (RFHIDSchedule)dlsym(handle, "IOHIDEventSystemClientUnscheduleWithRunLoop");
        RFHIDTypeFunction = (RFHIDType)dlsym(handle, "IOHIDEventGetType");
        RFHIDIntegerFunction = (RFHIDInteger)dlsym(handle, "IOHIDEventGetIntegerValue");
        RFHIDFloatFunction = (RFHIDFloat)dlsym(handle, "IOHIDEventGetFloatValue");
        RFHIDServicesFunction = (RFHIDServices)dlsym(handle, "IOHIDEventSystemClientCopyServices");
        RFHIDCopyPropertyFunction = (RFHIDCopyProperty)dlsym(handle, "IOHIDServiceClientCopyProperty");
        RFHIDSetPropertyFunction = (RFHIDSetProperty)dlsym(handle, "IOHIDServiceClientSetProperty");
        loaded = RFHIDCreateFunction && RFHIDRegisterFunction && RFHIDScheduleFunction && RFHIDUnscheduleFunction
            && RFHIDTypeFunction && RFHIDIntegerFunction && RFHIDFloatFunction;
    });
    if (!loaded) RFTrace("lock touch symbols unavailable");
    return loaded;
}

static dispatch_queue_t RFLockQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.refresher.lock.mode", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

static NSInteger RFLockNumber(CFTypeRef service, CFStringRef key) {
    CFTypeRef value = RFHIDCopyPropertyFunction(service, key);
    if (!value) return -1;
    NSInteger result = CFGetTypeID(value) == CFNumberGetTypeID() ? [(__bridge NSNumber *)value integerValue] : -1;
    CFRelease(value);
    return result;
}

static void RFLockEachTouchService(void (^body)(CFTypeRef service)) {
    if (!RFHIDLoad()) return;
    if (!RFHIDServicesFunction || !RFHIDCopyPropertyFunction || !RFHIDSetPropertyFunction) {
        RFTrace("lock mode symbols unavailable");
        return;
    }
    RFHIDRef client = RFHIDCreateFunction(kCFAllocatorDefault);
    if (!client) return;
    CFArrayRef services = RFHIDServicesFunction(client);
    if (services) {
        for (id service in (__bridge NSArray *)services) {
            CFTypeRef reference = (__bridge CFTypeRef)service;
            if (RFLockNumber(reference, CFSTR("PrimaryUsagePage")) != RF_TOUCH_PAGE) continue;
            if (RFLockNumber(reference, CFSTR("PrimaryUsage")) != RF_TOUCH_USAGE) continue;
            body(reference);
        }
        CFRelease(services);
    }
    CFRelease((CFTypeRef)client);
}

static void RFLockSetMode(NSInteger mode) {
    RFLockEachTouchService(^(CFTypeRef service) {
        NSInteger before = RFLockNumber(service, RF_TOUCH_MODE_KEY);
        RFTrace("lock mode writing %ld", (long)mode);
        Boolean accepted = RFHIDSetPropertyFunction(service, RF_TOUCH_MODE_KEY, (__bridge CFTypeRef)@(mode));
        NSInteger after = RFLockNumber(service, RF_TOUCH_MODE_KEY);
        RFTrace("lock mode set=%ld before=%ld accepted=%d after=%ld", (long)mode, (long)before, accepted, (long)after);
    });
}

void RFLockTouchModeRecover(void) {
    dispatch_async(RFLockQueue(), ^{
        RFLockEachTouchService(^(CFTypeRef service) {
            NSInteger current = RFLockNumber(service, RF_TOUCH_MODE_KEY);
            RFTrace("lock mode recover current=%ld", (long)current);
            if (current != RF_TOUCH_MODE_ACTIVE) return;
            RFTrace("lock mode writing %d", RF_TOUCH_MODE_NORMAL);
            RFHIDSetPropertyFunction(service, RF_TOUCH_MODE_KEY, (__bridge CFTypeRef)@(RF_TOUCH_MODE_NORMAL));
        });
    });
}

static void RFLockTap(CFAbsoluteTime end) {
    RFLockAction single = RFLockSingleTapAction();
    RFLockAction twice = RFLockDoubleTapAction();
    if (twice == RFLockActionNone) {
        if (single != RFLockActionNone) RFLockPerform(single);
        return;
    }
    if (RFLockLastTap > 0 && end - RFLockLastTap < RF_TAP_INTERVAL) {
        RFLockLastTap = 0;
        [RFLockSingleTimer invalidate];
        RFLockSingleTimer = nil;
        RFLockPerform(twice);
        return;
    }
    RFLockLastTap = end;
    if (single == RFLockActionNone) return;
    RFLockSingleTimer = [NSTimer scheduledTimerWithTimeInterval:RF_SINGLE_DELAY repeats:NO block:^(NSTimer *timer) {
        RFLockSingleTimer = nil;
        RFLockLastTap = 0;
        RFLockPerform(single);
    }];
}

static void RFLockFinish(CFAbsoluteTime end) {
    double along = RFLockLastX - RFLockStartX;
    double across = RFLockLastY - RFLockStartY;
    double duration = end - RFLockStartTime;
    RFTrace("lock gesture along=%.3f across=%.3f duration=%.3f", along, across, duration);
    if (fabs(along) >= RF_SWIPE_DISTANCE && fabs(along) > fabs(across) * RF_SWIPE_RATIO && duration < RF_SWIPE_DURATION) {
        RFLockAction action = along > 0 ? RFLockSwipeUpAction() : RFLockSwipeDownAction();
        if (action != RFLockActionNone) RFLockPerform(action);
        return;
    }
    if (hypot(along, across) < RF_TAP_DISTANCE && duration < RF_TAP_DURATION) RFLockTap(end);
}

static void RFLockCancelTouch(void) {
    RFLockTouching = NO;
    [RFLockWatchdog invalidate];
    RFLockWatchdog = nil;
}

static void RFLockEndTouch(CFAbsoluteTime end) {
    RFLockCancelTouch();
    RFLockFinish(end);
}

static void RFLockWatch(void) {
    [RFLockWatchdog invalidate];
    RFLockWatchdog = [NSTimer scheduledTimerWithTimeInterval:RF_WATCH_INTERVAL repeats:YES block:^(NSTimer *timer) {
        if (CFAbsoluteTimeGetCurrent() - RFLockLastEvent < RF_RELEASE_TIMEOUT) return;
        RFTrace("lock touch watchdog");
        RFLockEndTouch(RFLockLastEvent);
    }];
}

static void RFLockHandle(void *target, void *refcon, void *service, RFHIDRef event) {
    if (RFHIDTypeFunction(event) != RF_HID_DIGITIZER_TYPE) return;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - RFLockClientTime < RF_SETTLE_DELAY) {
        RFLockCancelTouch();
        return;
    }
    CFIndex range = RFHIDIntegerFunction(event, RF_HID_FIELD_RANGE);
    double x = RFHIDFloatFunction(event, RF_HID_FIELD_X);
    double y = RFHIDFloatFunction(event, RF_HID_FIELD_Y);
    if (range != 0) {
        if (!RFLockTouching) {
            RFLockTouching = YES;
            [RFLockSingleTimer invalidate];
            RFLockSingleTimer = nil;
            RFLockStartX = x;
            RFLockStartY = y;
            RFLockStartTime = now;
            RFLockWatch();
        }
        RFLockLastX = x;
        RFLockLastY = y;
        RFLockLastEvent = now;
    } else if (RFLockTouching) {
        RFTrace("lock touch up");
        RFLockEndTouch(now);
    }
}

void RFLockTouchStart(void) {
    if (RFLockClient || !RFHIDLoad()) return;
    RFHIDRef client = RFHIDCreateFunction(kCFAllocatorDefault);
    if (!client) {
        RFTrace("lock touch client unavailable");
        return;
    }
    RFHIDRegisterFunction(client, RFLockHandle, NULL, NULL);
    RFHIDScheduleFunction(client, CFRunLoopGetMain(), kCFRunLoopDefaultMode);
    RFLockClient = client;
    RFLockClientTime = CFAbsoluteTimeGetCurrent();
    RFLockCancelTouch();
    RFTrace("lock touch started");
    RFLockAssertionHold();
    RFLockGeneration++;
    NSUInteger generation = RFLockGeneration;
    RFLockModeChanged = YES;
    for (size_t index = 0; index < sizeof(RFLockModeDelays) / sizeof(RFLockModeDelays[0]); index++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(RFLockModeDelays[index] * NSEC_PER_SEC)), RFLockQueue(), ^{
            if (generation == RFLockGeneration) RFLockSetMode(RF_TOUCH_MODE_ACTIVE);
        });
    }
}

void RFLockTouchStop(void) {
    RFLockGeneration++;
    [RFLockSingleTimer invalidate];
    RFLockSingleTimer = nil;
    RFLockCancelTouch();
    RFLockLastTap = 0;
    if (!RFLockClient) return;
    if (RFLockModeChanged) {
        RFLockModeChanged = NO;
        RFLockTouchModeRecover();
    }
    RFHIDUnscheduleFunction(RFLockClient, CFRunLoopGetMain(), kCFRunLoopDefaultMode);
    CFRelease((CFTypeRef)RFLockClient);
    RFLockClient = NULL;
    RFLockAssertionDrop();
    RFTrace("lock touch stopped");
}
