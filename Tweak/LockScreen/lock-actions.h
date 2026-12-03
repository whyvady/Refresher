#pragma once
#import "lock-config.h"

FOUNDATION_EXTERN id RFLockSharedObject(NSString *className);
FOUNDATION_EXTERN void RFLockPerform(RFLockAction action);
FOUNDATION_EXTERN void RFLockDevice(void);
