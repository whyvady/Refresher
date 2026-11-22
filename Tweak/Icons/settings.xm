#import <UIKit/UIKit.h>
#import "app-options.h"
#import "assets.h"
#import "calendar-icon.h"
#import "icon-lookup.h"
#import "icon-shape.h"
#import "preferences.h"
#import "shared.h"

static const CGFloat RFSettingsMaxIconWidth = 40;
static NSString *const RFSettingsCalendarBundle = @"com.apple.mobilecal";
static NSCache *RFSettingsCache;
static NSString *RFSettingsSignature;

static NSDictionary *RFSettingsBundles(void) {
    static NSDictionary *bundles;
    static dispatch_once_t token;
    dispatch_once(&token, ^{
        bundles = @{
            @"MAIL": @"com.apple.mobilemail",
            @"CONTACTS": @"com.apple.MobileAddressBook",
            @"CALENDAR": RFSettingsCalendarBundle,
            @"NOTES": @"com.apple.mobilenotes",
            @"REMINDERS": @"com.apple.reminders",
            @"VOICE_MEMOS": @"com.apple.VoiceMemos",
            @"FACETIME": @"com.apple.facetime",
            @"MAPS": @"com.apple.Maps",
            @"TVAPP": @"com.apple.tv",
            @"Photos": @"com.apple.mobileslideshow",
            @"CAMERA": @"com.apple.camera",
            @"GAMECENTER": @"com.apple.gamecenter",
            @"STORE": @"com.apple.AppStore"
        };
    });
    return bundles;
}

static NSDictionary *RFSettingsNames(void) {
    static NSDictionary *names;
    static dispatch_once_t token;
    dispatch_once(&token, ^{
        names = @{
            @"General": @"settings",
            @"GAMECENTER": @"games",
            @"STORE": @"app-store",
            @"ACCOUNTS_AND_PASSWORDS": @"passwords"
        };
    });
    return names;
}

static NSString *RFSettingsString(id value) {
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

static NSString *RFSettingsBundleID(PSSpecifier *specifier) {
    NSString *bundleID = RFSettingsString([specifier propertyForKey:@"appIDForLazyIcon"]);
    if (!bundleID.length) bundleID = RFSettingsString([specifier propertyForKey:@"AppBundleID"]);
    if (!bundleID.length) bundleID = RFSettingsBundles()[specifier.identifier ?: @""];
    return bundleID;
}

static BOOL RFSettingsIsDynamicCalendar(NSString *bundleID, NSString *alternative) {
    return !alternative.length
        && [bundleID isEqualToString:RFSettingsCalendarBundle]
        && RFBoolPreference(@"customCalendar", YES);
}

static UIImage *RFSettingsSource(PSSpecifier *specifier, NSString *bundleID, NSString *alternative, UIImage *original) {
    if (RFSettingsIsDynamicCalendar(bundleID, alternative)) {
        UIImage *calendar = RFCalendarIcon(original.size, original.scale);
        if (calendar) return calendar;
    }
    if (bundleID.length) {
        UIImage *image = RFIconSource(bundleID, specifier.name, alternative);
        if (image) return image;
    }
    NSArray *names = @[RFIconSlug(specifier.name ?: @""), RFSettingsNames()[specifier.identifier ?: @""] ?: @""];
    for (NSString *name in names) {
        if (!name.length) continue;
        UIImage *image = RFIconImage(nil, name);
        if (image) return image;
    }
    return nil;
}

static UIImage *RFSettingsDraw(UIImage *source, CGSize size, CGFloat scale) {
    CGRect bounds = CGRectMake(0, 0, size.width, size.height);
    UIGraphicsBeginImageContextWithOptions(size, NO, scale);
    CGContextSetInterpolationQuality(UIGraphicsGetCurrentContext(), kCGInterpolationHigh);
    [RFIconShapePath(bounds) addClip];
    [source drawInRect:bounds];
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

static UIImage *RFSettingsReplacement(PSSpecifier *specifier, UIImage *original) {
    if (!specifier || !original) return nil;
    NSString *bundleID = RFSettingsBundleID(specifier);
    NSString *alternative = bundleID.length ? RFAlternativeIcon(bundleID) : nil;
    NSString *stamp = RFSettingsIsDynamicCalendar(bundleID, alternative) ? RFCalendarStamp() : @"";
    NSString *key = [NSString stringWithFormat:@"%@|%@|%@|%@|%@|%.0fx%.0f@%.0f", RFIconTheme(),
                     specifier.identifier ?: @"", bundleID ?: @"", alternative ?: @"", stamp,
                     original.size.width, original.size.height, original.scale];
    id cached = [RFSettingsCache objectForKey:key];
    if (cached) return cached == [NSNull null] ? nil : cached;
    UIImage *source = RFSettingsSource(specifier, bundleID, alternative, original);
    UIImage *result = source ? RFSettingsDraw(source, original.size, original.scale) : nil;
    [RFSettingsCache setObject:result ?: [NSNull null] forKey:key];
    return result;
}

static void RFSettingsApply(PSTableCell *cell) {
    UIImageView *view = cell.imageView;
    UIImage *original = view.image;
    if (!original || original.size.width > RFSettingsMaxIconWidth) return;
    UIImage *replacement = RFSettingsReplacement(cell.specifier, original);
    if (replacement && view.image != replacement) view.image = replacement;
}

static void RFSettingsReloadCells(UIView *view) {
    if ([view isKindOfClass:NSClassFromString(@"PSTableCell")]) {
        PSTableCell *cell = (PSTableCell *)view;
        PSSpecifier *specifier = cell.specifier;
        if (specifier) [cell refreshCellContentsWithSpecifier:specifier];
        return;
    }
    for (UIView *subview in view.subviews) RFSettingsReloadCells(subview);
}

static NSString *RFSettingsCurrentSignature(void) {
    return [NSString stringWithFormat:@"%@|%@", RFIconTheme(), RFAlternativeSignature()];
}

%hook PSTableCell

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    %orig;
    RFSettingsApply(self);
}

- (void)setIcon:(UIImage *)icon {
    %orig;
    RFSettingsApply(self);
}

- (void)layoutSubviews {
    %orig;
    RFSettingsApply(self);
}

%end

%ctor {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.Preferences"]) return;
    if (!NSClassFromString(@"PSTableCell")) return;
    RFSettingsCache = [NSCache new];
    RFSettingsSignature = RFSettingsCurrentSignature();
    RFIconsOnReload(^{
        RFCalendarIconReset();
        [RFSettingsCache removeAllObjects];
    });
    RFOnPreferencesChange(^{
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *signature = RFSettingsCurrentSignature();
            if ([signature isEqualToString:RFSettingsSignature]) return;
            RFSettingsSignature = signature;
            RFCalendarIconReset();
            [RFSettingsCache removeAllObjects];
            for (UIWindow *window in [UIApplication sharedApplication].windows) RFSettingsReloadCells(window);
        });
    });
    %init;
}
