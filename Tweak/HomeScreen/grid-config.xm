#import <UIKit/UIKit.h>
#import "grid.h"
#import "icon-size.h"
#import "shared.h"
#import "keys.h"

static const RFGridLayout RFGridDefaults[2] = {
    {4, 5, 88, 241, 82},
    {5, 4, 60, 234, 82}
};

static NSString *const RFGridKeys[2][5] = {
    {
        RF_GRID_PORTRAIT_COLUMNS_KEY,
        RF_GRID_PORTRAIT_ROWS_KEY,
        RF_GRID_PORTRAIT_TOP_KEY,
        RF_GRID_PORTRAIT_BOTTOM_KEY,
        RF_GRID_PORTRAIT_SIDE_KEY
    },
    {
        RF_GRID_LANDSCAPE_COLUMNS_KEY,
        RF_GRID_LANDSCAPE_ROWS_KEY,
        RF_GRID_LANDSCAPE_TOP_KEY,
        RF_GRID_LANDSCAPE_BOTTOM_KEY,
        RF_GRID_LANDSCAPE_SIDE_KEY
    }
};

static RFGridConfig RFGridState;

static NSUInteger RFGridCount(NSString *key, NSUInteger fallback, NSUInteger low, NSUInteger high) {
    id value = RFPreference(key);
    NSInteger number = [value isKindOfClass:[NSNumber class]] ? [value integerValue] : (NSInteger)fallback;
    return (NSUInteger)MIN((NSInteger)high, MAX((NSInteger)low, number));
}

static CGFloat RFGridLength(NSString *key, CGFloat fallback, CGFloat high) {
    id value = RFPreference(key);
    CGFloat number = [value isKindOfClass:[NSNumber class]] ? [value doubleValue] : fallback;
    return round(MIN(high, MAX(0.0, number)));
}

static NSUInteger RFGridSlot(NSInteger orientation) {
    return UIInterfaceOrientationIsLandscape((UIInterfaceOrientation)orientation) ? 1 : 0;
}

void RFGridLoad(void) {
    RFGridState.enabled = RFBoolPreference(RF_GRID_ENABLED_KEY, NO);
    for (NSUInteger slot = 0; slot < 2; slot++) {
        RFGridLayout fallback = RFGridDefaults[slot];
        RFGridLayout *layout = &RFGridState.layouts[slot];
        layout->columns = RFGridCount(RFGridKeys[slot][0], fallback.columns, 2, slot ? RF_GRID_LONG_EDGE : RF_GRID_SHORT_EDGE);
        layout->rows = RFGridCount(RFGridKeys[slot][1], fallback.rows, 2, slot ? RF_GRID_SHORT_EDGE : RF_GRID_LONG_EDGE);
        layout->top = RFGridLength(RFGridKeys[slot][2], fallback.top, RF_GRID_MAX_VERTICAL);
        layout->bottom = RFGridLength(RFGridKeys[slot][3], fallback.bottom, RF_GRID_MAX_VERTICAL);
        layout->side = RFGridLength(RFGridKeys[slot][4], fallback.side, RF_GRID_MAX_SIDE);
    }
}

RFGridConfig RFGridCurrent(void) {
    return RFGridState;
}

BOOL RFGridConfigsDiffer(RFGridConfig first, RFGridConfig second) {
    if (first.enabled != second.enabled) return YES;
    for (NSUInteger slot = 0; slot < 2; slot++) {
        RFGridLayout a = first.layouts[slot];
        RFGridLayout b = second.layouts[slot];
        if (a.columns != b.columns || a.rows != b.rows || a.top != b.top
            || a.bottom != b.bottom || a.side != b.side) {
            return YES;
        }
    }
    return NO;
}

NSUInteger RFGridCapacityOf(RFGridConfig config) {
    if (!config.enabled) return RF_GRID_STOCK_CAPACITY;
    NSUInteger portrait = config.layouts[0].columns * config.layouts[0].rows;
    NSUInteger landscape = config.layouts[1].columns * config.layouts[1].rows;
    return MIN(portrait, landscape);
}

NSUInteger RFGridCapacity(void) {
    return RFGridCapacityOf(RFGridState);
}

NSInteger RFGridListOrientation(UIView *list) {
    UIInterfaceOrientation interface = [UIApplication sharedApplication].statusBarOrientation;
    if (interface != UIInterfaceOrientationUnknown) return interface;
    return [(id<RFGridListView>)list orientation];
}

NSUInteger RFGridColumns(NSInteger orientation) {
    return RFGridState.layouts[RFGridSlot(orientation)].columns;
}

NSUInteger RFGridRows(NSInteger orientation) {
    return RFGridState.layouts[RFGridSlot(orientation)].rows;
}

static CGFloat RFGridBottomGap(UIView *list) {
    CGFloat height = list.window ? CGRectGetHeight(list.window.bounds) : CGRectGetHeight([UIScreen mainScreen].bounds);
    return height - CGRectGetMaxY(list.frame);
}

CGFloat RFGridInset(UIView *list, NSInteger orientation, RFGridEdge edge) {
    RFGridLayout layout = RFGridState.layouts[RFGridSlot(orientation)];
    CGFloat shrink = RFIconShrink(orientation);
    switch (edge) {
        case RFGridEdgeSide:
            return layout.side - shrink;
        case RFGridEdgeTop:
            return layout.top - CGRectGetMinY(list.frame) - shrink;
        case RFGridEdgeBottom:
            return layout.bottom - RFGridBottomGap(list) - RFIconLabelHeight() - shrink;
    }
    return 0;
}

CGFloat RFGridOverflow(UIView *list, NSInteger orientation) {
    if (!RFGridState.enabled) return 0;
    return MAX(0.0, ceil(-RFGridInset(list, orientation, RFGridEdgeBottom)));
}
