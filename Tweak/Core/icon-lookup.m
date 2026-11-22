#import "icon-lookup.h"
#import "assets.h"
NSString *RFIconSlug(NSString *text) {
    NSCharacterSet *separators = [NSCharacterSet alphanumericCharacterSet].invertedSet;
    NSArray *parts = [text.lowercaseString componentsSeparatedByCharactersInSet:separators];
    parts = [parts filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
    return [parts componentsJoinedByString:@"-"];
}
NSArray *RFIconCandidates(NSString *bundleID, NSString *displayName) {
    NSString *slug = RFIconSlug(displayName ?: @"");
    NSString *last = [bundleID.lowercaseString componentsSeparatedByString:@"."].lastObject ?: @"";
    return @[
        RFIconAlias(bundleID) ?: @"",
        RFIconAlias(slug) ?: @"",
        slug,
        last
    ];
}
UIImage *RFIconSource(NSString *bundleID, NSString *displayName, NSString *alternative) {
    NSMutableArray *names = [NSMutableArray arrayWithObject:alternative ?: @""];
    [names addObjectsFromArray:RFIconCandidates(bundleID, displayName)];
    for (NSString *name in names) {
        if (!name.length) continue;
        UIImage *image = RFIconImage(nil, name);
        if (image) return image;
    }
    return nil;
}
