#pragma once
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, RFLockAction) {
    RFLockActionNone,
    RFLockActionScreenOn,
    RFLockActionUnlock,
    RFLockActionControlCenter,
    RFLockActionNotifications
};

FOUNDATION_EXTERN BOOL RFLockEnabled(void);
FOUNDATION_EXTERN RFLockAction RFLockSingleTapAction(void);
FOUNDATION_EXTERN RFLockAction RFLockDoubleTapAction(void);
FOUNDATION_EXTERN RFLockAction RFLockSwipeUpAction(void);
FOUNDATION_EXTERN RFLockAction RFLockSwipeDownAction(void);
FOUNDATION_EXTERN BOOL RFLockHasScreenOffActions(void);
FOUNDATION_EXTERN BOOL RFLockDoubleTapHome(void);
FOUNDATION_EXTERN BOOL RFLockDoubleTapLockScreen(void);
FOUNDATION_EXTERN NSInteger RFLockIdleMinutes(void);
FOUNDATION_EXTERN BOOL RFLockStayAwakeCharging(void);
FOUNDATION_EXTERN BOOL RFLockSleepEnabled(void);
FOUNDATION_EXTERN NSInteger RFLockSleepFrom(void);
FOUNDATION_EXTERN NSInteger RFLockSleepTo(void);
