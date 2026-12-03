#pragma once
#import <UIKit/UIKit.h>

@protocol RFLockSharedClass <NSObject>
+ (id)sharedInstance;
@end

@protocol RFLockBacklight <NSObject>
- (void)turnOnScreenFullyWithBacklightSource:(long long)source;
@end

@protocol RFLockManager <NSObject>
- (BOOL)isUILocked;
- (void)unlockUIFromSource:(int)source withOptions:(id)options;
@end

@protocol RFLockControlCenter <NSObject>
- (void)presentAnimated:(BOOL)animated;
@end

@protocol RFLockCoverSheet <NSObject>
- (void)setCoverSheetPresented:(BOOL)presented animated:(BOOL)animated withCompletion:(id)completion;
@end

@protocol RFLockApplication <NSObject>
- (void)_simulateLockButtonPress;
@end

@protocol RFLockIcons <NSObject>
- (BOOL)isEditing;
@end

@interface SBRootFolderView : UIView
@end

@interface SBDashBoardView : UIView
@end
