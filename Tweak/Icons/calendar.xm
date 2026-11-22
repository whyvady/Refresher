#import <UIKit/UIKit.h>
#import "app-options.h"
#import "assets.h"
#import "calendar-icon.h"
#import "springboard.h"
#import "shared.h"

@interface SBCalendarApplicationIcon : SBApplicationIcon
@end

static UIImage *RFCalendarApply(SBIcon *icon, UIImage *original) {
    if (!original || RFAlternativeIcon([icon leafIdentifier])) return original;
    return RFCalendarIcon(original.size, original.scale) ?: original;
}

%hook SBCalendarApplicationIcon

- (UIImage *)generateIconImage:(int)format {
    return RFCalendarApply(self, %orig);
}

- (UIImage *)getUnmaskedIconImage:(int)format {
    return RFCalendarApply(self, %orig);
}

%end

%ctor {
    if (!RFIsSpringBoard() || !RFBoolPreference(@"customCalendar", YES)) return;
    RFIconsOnReload(^{
        RFCalendarIconReset();
    });
    %init;
}
