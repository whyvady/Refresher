#pragma once
#import <UIKit/UIKit.h>

#define RF_ICON_SIZE_MIN 40
#define RF_ICON_SIZE_MAX 100

FOUNDATION_EXTERN BOOL RFIconMeasure(void);
FOUNDATION_EXTERN BOOL RFIconSizeLoad(void);
FOUNDATION_EXTERN BOOL RFIconSizeActive(void);
FOUNDATION_EXTERN CGFloat RFIconLabelHeight(void);
FOUNDATION_EXTERN CGFloat RFIconSize(NSInteger orientation);
FOUNDATION_EXTERN CGFloat RFIconShrink(NSInteger orientation);
FOUNDATION_EXTERN void RFIconSizeSync(UIView *list, NSInteger orientation, BOOL force);
