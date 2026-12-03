#import <UIKit/UIKit.h>
#import <objc/message.h>
#import "apps.h"
#import "app-options.h"
#import "assets.h"
#import "icon-lookup.h"
#import "icon-views.h"
#import "springboard.h"
#import "shared.h"
static NSCache *RFAppsCache;
static NSMutableDictionary *RFAppsNames;
static NSString *RFAppsSignature;
static __thread BOOL RFAppsIgnoreAlternative;
static void RFAppsRemember(NSString *bundleID, SBIcon *icon) {
    NSString *key = bundleID.lowercaseString;
    @synchronized (RFAppsNames) {
        if (RFAppsNames[key]) return;
    }
    NSString *name = [icon displayName];
    if (!name.length) return;
    @synchronized (RFAppsNames) {
        RFAppsNames[key] = name;
    }
}
static UIImage *RFAppsCompose(NSString *bundleID, CGSize size, CGFloat scale) {
    if (!bundleID.length || size.width <= 0 || size.height <= 0) return nil;
    NSString *alternative = RFAppsIgnoreAlternative ? nil : RFAlternativeIcon(bundleID);
    NSString *key = [NSString stringWithFormat:@"%@|%@|%@|%.0fx%.0f@%.0f",
                     RFIconTheme(), bundleID, alternative ?: @"", size.width, size.height, scale];
    id cached = [RFAppsCache objectForKey:key];
    if (cached) return cached == [NSNull null] ? nil : cached;
    UIImage *source = RFIconSource(bundleID, alternative);
    UIImage *result = nil;
    if (source) {
        UIGraphicsBeginImageContextWithOptions(size, NO, scale);
        CGContextSetInterpolationQuality(UIGraphicsGetCurrentContext(), kCGInterpolationHigh);
        [source drawInRect:CGRectMake(0, 0, size.width, size.height)];
        result = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    }
    [RFAppsCache setObject:result ?: [NSNull null] forKey:key];
    return result;
}
static UIImage *RFAppsApply(SBIcon *icon, NSString *bundleID, UIImage *original) {
    if (!original || !bundleID.length) return original;
    RFAppsRemember(bundleID, icon);
    return RFAppsCompose(bundleID, original.size, original.scale) ?: original;
}
UIImage *RFAppsDefaultIcon(id icon) {
    RFAppsIgnoreAlternative = YES;
    UIImage *image = ((UIImage *(*)(id, SEL, int))objc_msgSend)(icon, @selector(generateIconImage:), 2);
    RFAppsIgnoreAlternative = NO;
    return image;
}
NSArray *RFAppsOwnIconNames(id icon) {
    SBIcon *source = icon;
    NSString *bundleID = [source leafIdentifier];
    if (!bundleID.length) return @[];
    RFAppsRemember(bundleID, source);
    NSString *identifier = bundleID.lowercaseString;
    for (NSString *theme in @[@"Light", @"Dark"]) {
        if (RFAppIconImage(RFIconVariantName(identifier, theme))) return @[identifier];
    }
    return @[];
}
NSString *RFAppsTitle(NSString *identifier) {
    if (!identifier.length) return nil;
    @synchronized (RFAppsNames) {
        return RFAppsNames[identifier.lowercaseString];
    }
}
void RFAppsRefresh(NSString *bundleID) {
    RFAppsSignature = RFAlternativeSignature();
    RFIconViewsRefresh(bundleID);
}
%hook SBApplicationIcon
- (UIImage *)__loadUnmaskedIconImageForFormat:(int)format bundleIdentifier:(NSString *)bundleID {
    return RFAppsApply(self, bundleID, %orig);
}
- (UIImage *)generateIconImage:(int)format {
    return RFAppsApply(self, [self leafIdentifier], %orig);
}
- (UIImage *)getUnmaskedIconImage:(int)format {
    return RFAppsApply(self, [self leafIdentifier], %orig);
}
%end
%ctor {
    if (!RFIsSpringBoard()) return;
    RFAppsCache = [NSCache new];
    RFAppsNames = [NSMutableDictionary dictionary];
    RFAppsSignature = RFAlternativeSignature();
    RFIconsOnReload(^{
        [RFAppsCache removeAllObjects];
    });
    RFOnPreferencesChange(^{
        NSString *signature = RFAlternativeSignature();
        if ([signature isEqualToString:RFAppsSignature]) return;
        RFAppsSignature = signature;
        RFIconViewsRefresh(nil);
    });
    %init;
}
