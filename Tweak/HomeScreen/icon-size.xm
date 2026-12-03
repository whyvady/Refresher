#import <objc/runtime.h>
#import "icon-size.h"
#import "grid.h"
#import "shared.h"
#import "keys.h"
#import "trace.h"

@protocol RFIconMetrics <NSObject>
+ (CGSize)maximumIconSize;
+ (CGSize)defaultIconSize;
+ (CGSize)defaultIconImageSize;
@end

@protocol RFIconViewScaling <NSObject>
- (double)iconContentScale;
- (void)setIconContentScale:(double)scale;
- (BOOL)isIconContentScalingEnabled;
- (void)setIconContentScalingEnabled:(BOOL)enabled;
@end

static const void *RFIconAppliedKey = &RFIconAppliedKey;

static struct {
    BOOL matchDock;
    CGFloat sizes[2];
} RFIconState;

static struct {
    BOOL measured;
    CGFloat base;
    CGFloat label;
    CGFloat dock;
} RFIconMetricsState;

static double RFDockScale = 0;
static BOOL RFDockApplyPending = NO;

static NSUInteger RFIconSlot(NSInteger orientation) {
    return UIInterfaceOrientationIsLandscape((UIInterfaceOrientation)orientation) ? 1 : 0;
}

BOOL RFIconMeasure(void) {
    if (RFIconMetricsState.measured) return NO;
    Class<RFIconMetrics> iconView = NSClassFromString(@"SBIconView");
    if (!iconView) return NO;
    CGSize image = [iconView defaultIconImageSize];
    CGSize full = [iconView defaultIconSize];
    if (image.width <= 0) return NO;
    CGFloat dockWidth = 0;
    Class<RFIconMetrics> dock = NSClassFromString(@"SBFloatingDockView");
    if (dock && [dock respondsToSelector:@selector(maximumIconSize)]) {
        dockWidth = [dock maximumIconSize].width;
    }
    RFIconMetricsState.base = image.width;
    RFIconMetricsState.label = MAX(0.0, full.height - image.height);
    RFIconMetricsState.dock = dockWidth;
    RFIconMetricsState.measured = YES;
    RFTrace("measure base=%.1f label=%.1f dock=%.1f", image.width, RFIconMetricsState.label, dockWidth);
    return YES;
}

CGFloat RFIconLabelHeight(void) {
    return RFIconMetricsState.measured ? RFIconMetricsState.label : 0;
}

static CGFloat RFIconNumber(NSString *key) {
    id value = RFPreference(key);
    if (![value isKindOfClass:[NSNumber class]]) return 0;
    return round(MIN((CGFloat)RF_ICON_SIZE_MAX, MAX((CGFloat)RF_ICON_SIZE_MIN, [value doubleValue])));
}

BOOL RFIconSizeLoad(void) {
    BOOL matchDock = RFBoolPreference(RF_ICON_SIZE_DOCK_KEY, NO) && RFBoolPreference(RF_DOCK_ENABLED_KEY, YES);
    CGFloat portrait = RFIconNumber(RF_ICON_SIZE_PORTRAIT_KEY);
    CGFloat landscape = RFIconNumber(RF_ICON_SIZE_LANDSCAPE_KEY);
    BOOL changed = matchDock != RFIconState.matchDock
        || portrait != RFIconState.sizes[0]
        || landscape != RFIconState.sizes[1];
    RFIconState.matchDock = matchDock;
    RFIconState.sizes[0] = portrait;
    RFIconState.sizes[1] = landscape;
    return changed;
}

BOOL RFIconSizeActive(void) {
    return RFIconState.matchDock || RFIconState.sizes[0] > 0 || RFIconState.sizes[1] > 0;
}

CGFloat RFIconSize(NSInteger orientation) {
    if (!RFIconMetricsState.measured) return 0;
    if (RFIconState.matchDock) {
        if (RFDockScale > 0) return RFIconMetricsState.base * RFDockScale;
        return RFIconMetricsState.dock > 0 ? RFIconMetricsState.dock : RFIconMetricsState.base;
    }
    CGFloat size = RFIconState.sizes[RFIconSlot(orientation)];
    return size > 0 ? size : RFIconMetricsState.base;
}

CGFloat RFIconShrink(NSInteger orientation) {
    if (!RFIconMetricsState.measured) return 0;
    return (RFIconMetricsState.base - RFIconSize(orientation)) / 2.0;
}

static CGFloat RFIconFactor(NSInteger orientation) {
    if (!RFIconMetricsState.measured) return 1.0;
    return MIN(2.0, MAX(0.25, RFIconSize(orientation) / RFIconMetricsState.base));
}

static void RFIconApplyIcon(id<RFIconViewScaling> icon, CGFloat factor) {
    if (![icon isIconContentScalingEnabled]) {
        [icon setIconContentScalingEnabled:YES];
        [icon setIconContentScale:1.0];
        [icon setIconContentScale:factor];
        return;
    }
    if (fabs([icon iconContentScale] - factor) >= 0.001) [icon setIconContentScale:factor];
}

static void RFIconApplyViews(UIView *view, Class iconClass, CGFloat factor) {
    for (UIView *subview in view.subviews) {
        if ([subview isKindOfClass:iconClass]) {
            RFIconApplyIcon((id<RFIconViewScaling>)subview, factor);
        } else {
            RFIconApplyViews(subview, iconClass, factor);
        }
    }
}

void RFIconSizeSync(UIView *list, NSInteger orientation, BOOL force) {
    if (!RFIconMetricsState.measured) return;
    CGFloat factor = RFIconFactor(orientation);
    NSNumber *applied = objc_getAssociatedObject(list, RFIconAppliedKey);
    if (!applied && fabs(factor - 1.0) < 0.001) return;
    if (force || !applied || fabs(applied.doubleValue - factor) >= 0.001) {
        objc_setAssociatedObject(list, RFIconAppliedKey, @(factor), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        RFTrace("size sync factor=%.3f", factor);
        [(id<RFGridListView>)list setIconContentScale:factor];
    }
    Class iconClass = NSClassFromString(@"SBIconView");
    SEL enabling = @selector(setIconContentScalingEnabled:);
    if (iconClass && [iconClass instancesRespondToSelector:enabling]
        && [iconClass instancesRespondToSelector:@selector(isIconContentScalingEnabled)]
        && [iconClass instancesRespondToSelector:@selector(setIconContentScale:)]) {
        RFIconApplyViews(list, iconClass, factor);
    }
}

static void RFDockScaleChanged(double scale) {
    if (fabs(scale - RFDockScale) < 0.001) return;
    RFDockScale = scale;
    RFTrace("dock scale=%.3f", scale);
    if (!RFIconState.matchDock || RFDockApplyPending) return;
    RFDockApplyPending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        RFDockApplyPending = NO;
        RFGridApply(NO);
    });
}

%hook SBIconListView

- (void)setIconContentScale:(double)scale {
    %orig;
    Class dockClass = NSClassFromString(@"SBDockIconListView");
    if (dockClass && [(id)self isKindOfClass:dockClass]) RFDockScaleChanged(scale);
}

%end
