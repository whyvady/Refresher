#pragma once
#import <UIKit/UIKit.h>
FOUNDATION_EXTERN NSString *RFIconSlug(NSString *text);
FOUNDATION_EXTERN NSArray *RFIconCandidates(NSString *bundleID, NSString *displayName);
FOUNDATION_EXTERN UIImage *RFIconSource(NSString *bundleID, NSString *displayName, NSString *alternative);
