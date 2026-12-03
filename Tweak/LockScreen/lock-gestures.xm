#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "lock-private.h"
#import "lock-actions.h"
#import "lock-config.h"
#import "trace.h"

static NSString *const RFLockHomeName = @"home";
static NSString *const RFLockScreenName = @"lock";
static const void *RFLockTapKey = &RFLockTapKey;

@interface RFLockTapTarget : NSObject <UIGestureRecognizerDelegate>
+ (instancetype)shared;
@end

@implementation RFLockTapTarget

+ (instancetype)shared {
    static RFLockTapTarget *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [RFLockTapTarget new];
    });
    return shared;
}

- (void)handle:(UITapGestureRecognizer *)tap {
    if (tap.state != UIGestureRecognizerStateRecognized || !RFLockEnabled()) return;
    BOOL home = [tap.name isEqualToString:RFLockHomeName];
    if (!(home ? RFLockDoubleTapHome() : RFLockDoubleTapLockScreen())) return;
    id<RFLockIcons> icons = RFLockSharedObject(@"SBIconController");
    if (home && [icons respondsToSelector:@selector(isEditing)] && [icons isEditing]) return;
    RFTrace("lock double tap to lock (%s)", home ? "home" : "lock screen");
    RFLockDevice();
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    Class iconView = NSClassFromString(@"SBIconView");
    for (UIView *view = touch.view; view && view != gesture.view; view = view.superview) {
        if ([view isKindOfClass:UIControl.class]
            || [view isKindOfClass:UITableViewCell.class]
            || [view isKindOfClass:UICollectionViewCell.class]
            || (iconView && [view isKindOfClass:iconView])) return NO;
    }
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}

@end

static void RFLockInstallTap(UIView *view, NSString *name) {
    if (objc_getAssociatedObject(view, RFLockTapKey)) return;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:RFLockTapTarget.shared action:@selector(handle:)];
    tap.numberOfTapsRequired = 2;
    tap.cancelsTouchesInView = NO;
    tap.delaysTouchesBegan = NO;
    tap.delaysTouchesEnded = NO;
    tap.delegate = RFLockTapTarget.shared;
    tap.name = name;
    [view addGestureRecognizer:tap];
    objc_setAssociatedObject(view, RFLockTapKey, tap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    RFTrace("lock tap installed %s", name.UTF8String);
}

%hook SBRootFolderView

- (void)didMoveToWindow {
    %orig;
    if (self.window) RFLockInstallTap(self, RFLockHomeName);
}

%end

%hook SBDashBoardView

- (void)didMoveToWindow {
    %orig;
    if (self.window) RFLockInstallTap(self, RFLockScreenName);
}

%end
