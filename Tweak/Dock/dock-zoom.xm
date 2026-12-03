#import <UIKit/UIKit.h>
#import "shared.h"
#import "keys.h"
#import "trace.h"

@interface SBIconZoomAnimator : NSObject
@end

@interface SBScaleIconZoomAnimator : SBIconZoomAnimator
@end

static BOOL RFZoomHidesIcon(UIView *view) {
    if (!view || RFBoolPreference(RF_DOCK_ENABLED_KEY, YES)) return NO;
    Class dockList = NSClassFromString(@"SBDockIconListView");
    if (!dockList) return NO;
    for (UIView *current = view; current; current = current.superview) {
        if ([current isKindOfClass:dockList]) return YES;
    }
    return NO;
}

%group DockZoom

%hook SBIconZoomAnimator

- (id)iconViewForIcon:(id)icon {
    id view = %orig;
    if (RFZoomHidesIcon(view)) {
        RFTrace("zoom iconViewForIcon hidden dock icon");
        return nil;
    }
    return view;
}

%end

%hook SBScaleIconZoomAnimator

- (id)targetIconView {
    id view = %orig;
    if (RFZoomHidesIcon(view)) {
        RFTrace("zoom targetIconView hidden dock icon");
        return nil;
    }
    return view;
}

%end

%end

%ctor {
    if (!RFIsSpringBoard()) return;
    %init(DockZoom);
}
