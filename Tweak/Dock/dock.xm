#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "assets.h"
#import "corners.h"
#import "shared.h"
#import "keys.h"

@interface SBFloatingDockPlatterView : UIView
@end

@interface SBFloatingDockView : UIView
@end

@interface SBAppSuggestionManager : NSObject
- (void)_calculateBestSuggestionAndNotifyListeners;
@end

@interface SBFloatingDockSuggestionsModel : NSObject
- (SBAppSuggestionManager *)appSuggestionManager;
- (void)_performAppSuggestionChangedWithNewSuggestion:(id)suggestion;
@end

static const NSInteger RFDockBlurTag = 0x52464442;
static const void *RFDockStyleKey = &RFDockStyleKey;
static const void *RFDockRequestedKey = &RFDockRequestedKey;
static NSHashTable<UIView *> *RFDockPlatters;
static NSHashTable<UIView *> *RFDockViews;
static BOOL RFDockSetting = NO;

static NSNumber *RFDockBlurStyle(void) {
    NSString *style = RFStringPreference(@"dockStyle", @"System");
    if ([style isEqualToString:@"System"]) style = RFStringPreference(@"theme", @"Light");
    if ([style isEqualToString:@"Light"]) return @(UIBlurEffectStyleLight);
    if ([style isEqualToString:@"Dark"]) return @(UIBlurEffectStyleDark);
    return nil;
}

static UIView *RFDockBackground(UIView *platter) {
    Ivar ivar = class_getInstanceVariable([platter class], "_backgroundView");
    return ivar ? object_getIvar(platter, ivar) : nil;
}

static void RFDockApply(UIView *platter) {
    UIView *background = RFDockBackground(platter);
    if (!background) return;
    [RFDockPlatters addObject:platter];

    UIVisualEffectView *blur = (UIVisualEffectView *)[background viewWithTag:RFDockBlurTag];
    NSNumber *style = RFDockBlurStyle();

    if (!style) {
        if (blur) {
            [blur removeFromSuperview];
            for (UIView *subview in background.subviews) subview.hidden = NO;
        }
        return;
    }

    if (blur && ![objc_getAssociatedObject(blur, RFDockStyleKey) isEqual:style]) {
        [blur removeFromSuperview];
        blur = nil;
    }

    if (!blur) {
        blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:(UIBlurEffectStyle)style.integerValue]];
        blur.tag = RFDockBlurTag;
        blur.userInteractionEnabled = NO;
        blur.clipsToBounds = YES;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(blur, RFDockStyleKey, style, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [background addSubview:blur];
    }

    CGFloat radius = MAX(background.layer.cornerRadius, platter.layer.cornerRadius);
    for (UIView *subview in background.subviews) {
        if (subview != blur) radius = MAX(radius, subview.layer.cornerRadius);
    }
    RFSetCorners(blur.layer, radius);
    blur.frame = background.bounds;

    for (UIView *subview in background.subviews) {
        if (subview != blur) subview.hidden = YES;
    }
}

static BOOL RFDockVisible(void) {
    return RFBoolPreference(RF_DOCK_ENABLED_KEY, YES);
}

static void RFDockVisibilityApply(UIView *dock) {
    NSNumber *requested = objc_getAssociatedObject(dock, RFDockRequestedKey);
    BOOL hidden = RFDockVisible() ? requested.boolValue : YES;
    if (dock.hidden == hidden) return;
    RFDockSetting = YES;
    dock.hidden = hidden;
    RFDockSetting = NO;
}

#pragma mark - Suggested app (Handoff / Continuity) in Dock

static NSHashTable<SBFloatingDockSuggestionsModel *> *RFDockModels;
static BOOL RFDockLastHide = NO;
static BOOL RFDockForceUpdate = NO;

static BOOL RFDockHideSuggestion(void) {
    return [RFStringPreference(@"dockSuggestion", @"Show") isEqualToString:@"Hide"];
}

static void RFDockSuggestionApply(void) {
    BOOL hide = RFDockHideSuggestion();
    if (hide == RFDockLastHide) return;
    RFDockLastHide = hide;
    for (SBFloatingDockSuggestionsModel *model in RFDockModels.allObjects) {
        @try {
            if (hide) {
                RFDockForceUpdate = YES;
                [model _performAppSuggestionChangedWithNewSuggestion:nil];
                RFDockForceUpdate = NO;
            } else {
                [[model appSuggestionManager] _calculateBestSuggestionAndNotifyListeners];
            }
        } @catch (NSException *e) {
            RFDockForceUpdate = NO;
            NSLog(@"[Refresher] dock suggestion update failed: %@", e);
        }
    }
}

%group DockStyle

%hook SBFloatingDockPlatterView

- (void)layoutSubviews {
    %orig;
    RFDockApply(self);
}

- (void)didMoveToWindow {
    %orig;
    RFDockApply(self);
}

- (void)setLightStyle:(NSInteger)style {
    %orig;
    RFDockApply(self);
}

%end

%end

%group DockVisibility

%hook SBFloatingDockView

- (void)setHidden:(BOOL)hidden {
    if (!RFDockSetting) objc_setAssociatedObject(self, RFDockRequestedKey, @(hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig(RFDockVisible() ? hidden : YES);
}

- (void)didMoveToWindow {
    %orig;
    [RFDockViews addObject:self];
    RFDockVisibilityApply(self);
}

%end

%end

%group DockSuggestion

%hook SBFloatingDockSuggestionsModel

- (id)initWithMaximumNumberOfSuggestions:(NSUInteger)max
                          iconController:(id)iconController
                       recentsController:(id)recentsController
                         recentsDataStore:(id)dataStore
                          recentsDefaults:(id)defaults
                     floatingDockDefaults:(id)dockDefaults
                     appSuggestionManager:(id)manager
                          analyticsClient:(id)analytics
                    applicationController:(id)applicationController {
    id result = %orig;
    if (result) [RFDockModels addObject:result];
    return result;
}

- (BOOL)_shouldProcessAppSuggestion:(id)suggestion {
    if (RFDockHideSuggestion()) return NO;
    return %orig;
}

- (void)_performAppSuggestionChangedWithNewSuggestion:(id)suggestion {
    if (RFDockHideSuggestion() && !RFDockForceUpdate) return;
    %orig;
}

- (void)_appSuggestionsChanged:(id)notification {
    if (RFDockHideSuggestion()) return;
    %orig;
}

%end

%hook SBAppSuggestionManager

- (id)currentSuggestedApp {
    if (RFDockHideSuggestion()) return nil;
    return %orig;
}

%end

%end

%ctor {
    if (!RFIsSpringBoard()) return;
    RFDockPlatters = [NSHashTable weakObjectsHashTable];
    RFDockViews = [NSHashTable weakObjectsHashTable];
    RFDockModels = [NSHashTable weakObjectsHashTable];
    RFDockLastHide = RFDockHideSuggestion();
    RFOnPreferencesChange(^{
        for (UIView *platter in RFDockPlatters.allObjects) RFDockApply(platter);
        for (UIView *dock in RFDockViews.allObjects) RFDockVisibilityApply(dock);
        RFDockSuggestionApply();
    });
    %init(DockStyle);
    %init(DockVisibility);
    %init(DockSuggestion);
}
