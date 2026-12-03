#import "icon-lookup.h"
#import "assets.h"
NSString *RFIconSlug(NSString *text) {
    NSCharacterSet *separators = [NSCharacterSet alphanumericCharacterSet].invertedSet;
    NSArray *parts = [text.lowercaseString componentsSeparatedByCharactersInSet:separators];
    parts = [parts filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
    return [parts componentsJoinedByString:@"-"];
}
UIImage *RFIconSource(NSString *bundleID, NSString *alternative) {
    if (alternative.length) {
        UIImage *image = RFAppIconImage(alternative);
        if (image) return image;
    }
    return bundleID.length ? RFAppIconImage(bundleID.lowercaseString) : nil;
}
