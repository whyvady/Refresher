#pragma once
#import <UIKit/UIKit.h>

#define RF_GRID_STOCK_CAPACITY 20
#define RF_GRID_SHORT_EDGE 6
#define RF_GRID_LONG_EDGE 10
#define RF_GRID_MAX_SIDE 200
#define RF_GRID_MAX_VERTICAL 300

typedef struct {
    NSUInteger columns;
    NSUInteger rows;
    CGFloat top;
    CGFloat bottom;
    CGFloat side;
} RFGridLayout;

typedef struct {
    BOOL enabled;
    RFGridLayout layouts[2];
} RFGridConfig;

typedef NS_ENUM(NSInteger, RFGridEdge) {
    RFGridEdgeTop,
    RFGridEdgeBottom,
    RFGridEdgeSide
};

@protocol RFGridListView <NSObject>
- (NSInteger)orientation;
- (UIView *)viewForIcon:(id)icon;
- (void)setIconsNeedLayout;
- (void)layoutIconsNow;
- (double)iconContentScale;
- (void)setIconContentScale:(double)scale;
@end

@protocol RFGridListModel <NSObject, NSFastEnumeration>
- (void)removeIcon:(id)icon;
- (id)insertIcon:(id)icon atIndex:(NSUInteger *)index;
@end

@protocol RFGridFolder <NSObject>
- (NSUInteger)listCount;
- (NSUInteger)maxListCount;
- (id)listAtIndex:(NSUInteger)index;
- (id)addEmptyList;
@end

@protocol RFGridIconModel <NSObject>
- (id)rootFolder;
@end

FOUNDATION_EXTERN void RFGridLoad(void);
FOUNDATION_EXTERN RFGridConfig RFGridCurrent(void);
FOUNDATION_EXTERN BOOL RFGridConfigsDiffer(RFGridConfig first, RFGridConfig second);
FOUNDATION_EXTERN NSUInteger RFGridCapacityOf(RFGridConfig config);
FOUNDATION_EXTERN NSUInteger RFGridCapacity(void);
FOUNDATION_EXTERN NSInteger RFGridListOrientation(UIView *list);
FOUNDATION_EXTERN NSUInteger RFGridColumns(NSInteger orientation);
FOUNDATION_EXTERN NSUInteger RFGridRows(NSInteger orientation);
FOUNDATION_EXTERN CGFloat RFGridInset(UIView *list, NSInteger orientation, RFGridEdge edge);
FOUNDATION_EXTERN CGFloat RFGridOverflow(UIView *list, NSInteger orientation);
FOUNDATION_EXTERN void RFGridApply(BOOL capacityChanged);
FOUNDATION_EXTERN void RFGridReload(void);
