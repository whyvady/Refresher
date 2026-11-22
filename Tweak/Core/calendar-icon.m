#import "calendar-icon.h"
#import "app-options.h"
#import "assets.h"
#import "shared.h"

static NSString *RFCalendarKey;
static UIImage *RFCalendarCache;

static NSObject *RFCalendarLock(void) {
    static NSObject *lock;
    static dispatch_once_t token;
    dispatch_once(&token, ^{
        lock = [NSObject new];
    });
    return lock;
}

static NSDateComponents *RFCalendarComponents(void) {
    return [[NSCalendar autoupdatingCurrentCalendar]
        components:(NSCalendarUnitWeekday | NSCalendarUnitDay) fromDate:[NSDate date]];
}

NSString *RFCalendarStamp(void) {
    NSDateComponents *components = RFCalendarComponents();
    return [NSString stringWithFormat:@"%ld|%ld", (long)components.weekday, (long)components.day];
}

void RFCalendarIconReset(void) {
    @synchronized (RFCalendarLock()) {
        RFCalendarKey = nil;
        RFCalendarCache = nil;
    }
}

UIImage *RFCalendarIcon(CGSize size, CGFloat scale) {
    NSDateComponents *components = RFCalendarComponents();
    NSInteger weekday = components.weekday;
    NSInteger day = components.day;
    if (weekday < 1 || weekday > 7 || day < 1 || day > 31) return nil;
    NSString *key = [NSString stringWithFormat:@"%@|%ld|%ld|%.0fx%.0f@%.0f",
                     RFIconTheme(), (long)weekday, (long)day, size.width, size.height, scale];
    @synchronized (RFCalendarLock()) {
        if (RFCalendarCache && [RFCalendarKey isEqualToString:key]) return RFCalendarCache;
    }
    UIImage *background = RFIconImage(@"Calendar", @"bg");
    if (!background) return nil;
    UIImage *weekdayImage = RFIconImage(@"Calendar", [NSString stringWithFormat:@"wd-%ld", (long)weekday]);
    UIImage *dayImage = RFIconImage(@"Calendar", [NSString stringWithFormat:@"num-%ld", (long)day]);
    UIGraphicsBeginImageContextWithOptions(size, NO, scale);
    CGContextSetInterpolationQuality(UIGraphicsGetCurrentContext(), kCGInterpolationHigh);
    CGRect rect = CGRectMake(0, 0, size.width, size.height);
    [background drawInRect:rect];
    [weekdayImage drawInRect:rect];
    [dayImage drawInRect:rect];
    UIImage *result = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    @synchronized (RFCalendarLock()) {
        RFCalendarKey = key;
        RFCalendarCache = result;
    }
    return result;
}
