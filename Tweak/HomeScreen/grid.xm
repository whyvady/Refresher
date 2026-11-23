#import <objc/runtime.h>
#import "grid.h"
#import "icon-size.h"
#import "shared.h"
#import "assets.h"
#import "trace.h"

static BOOL RFGridIsRootList(id object) {
    static Class rootClass;
    static Class dockClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        rootClass = NSClassFromString(@"SBRootIconListView");
        dockClass = NSClassFromString(@"SBDockIconListView");
    });
    Class cls = object_isClass(object) ? object : [object class];
    if (!rootClass || ![cls isSubclassOfClass:rootClass]) return NO;
    return !(dockClass && [cls isSubclassOfClass:dockClass]);
}

%group Grid

%hook SBIconListView

+ (NSUInteger)iconColumnsForInterfaceOrientation:(NSInteger)orientation {
    if (RFGridCurrent().enabled && RFGridIsRootList(self)) return RFGridColumns(orientation);
    return %orig;
}

+ (NSUInteger)iconRowsForInterfaceOrientation:(NSInteger)orientation {
    if (RFGridCurrent().enabled && RFGridIsRootList(self)) return RFGridRows(orientation);
    return %orig;
}

+ (NSUInteger)maxVisibleIconRowsInterfaceOrientation:(NSInteger)orientation {
    if (RFGridCurrent().enabled && RFGridIsRootList(self)) return RFGridRows(orientation);
    return %orig;
}

+ (NSUInteger)maxIcons {
    if (RFGridCurrent().enabled && RFGridIsRootList(self)) return RFGridCapacity();
    return %orig;
}

+ (NSUInteger)maxVisibleIcons {
    if (RFGridCurrent().enabled && RFGridIsRootList(self)) return RFGridCapacity();
    return %orig;
}

- (NSUInteger)iconColumnsForCurrentOrientation {
    if (RFGridCurrent().enabled && RFGridIsRootList(self)) {
        return RFGridColumns(RFGridListOrientation((UIView *)self));
    }
    return %orig;
}

- (NSUInteger)iconRowsForCurrentOrientation {
    if (RFGridCurrent().enabled && RFGridIsRootList(self)) {
        return RFGridRows(RFGridListOrientation((UIView *)self));
    }
    return %orig;
}

- (NSUInteger)iconsInRowForSpacingCalculation {
    if (RFGridCurrent().enabled && RFGridIsRootList(self)) {
        return RFGridColumns(RFGridListOrientation((UIView *)self));
    }
    return %orig;
}

- (NSUInteger)iconRowsForSpacingCalculation {
    if (RFGridCurrent().enabled && RFGridIsRootList(self)) {
        return RFGridRows(RFGridListOrientation((UIView *)self));
    }
    return %orig;
}

%end

%hook SBRootIconListView

- (CGFloat)sideIconInset {
    if (!RFGridCurrent().enabled || !RFGridIsRootList(self)) return %orig;
    return RFGridInset((UIView *)self, RFGridListOrientation((UIView *)self), RFGridEdgeSide);
}

- (CGFloat)topIconInset {
    if (!RFGridCurrent().enabled || !RFGridIsRootList(self)) return %orig;
    return RFGridInset((UIView *)self, RFGridListOrientation((UIView *)self), RFGridEdgeTop);
}

- (CGFloat)bottomIconInset {
    if (!RFGridCurrent().enabled || !RFGridIsRootList(self)) return %orig;
    return RFGridInset((UIView *)self, RFGridListOrientation((UIView *)self), RFGridEdgeBottom);
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (%orig) return YES;
    if (!RFGridCurrent().enabled || !RFGridIsRootList(self)) return NO;
    UIView *list = (UIView *)self;
    CGFloat overflow = RFGridOverflow(list, RFGridListOrientation(list));
    CGSize size = list.bounds.size;
    return overflow > 0 && point.x >= 0 && point.x <= size.width
        && point.y > size.height && point.y <= size.height + overflow;
}

- (void)layoutSubviews {
    %orig;
    if (!RFGridIsRootList(self)) return;
    if (RFIconMeasure() && (RFGridCurrent().enabled || RFIconSizeActive())) {
        dispatch_async(dispatch_get_main_queue(), ^{
            RFGridApply(RFGridCurrent().enabled);
        });
    }
    RFIconSizeSync((UIView *)self, RFGridListOrientation((UIView *)self), NO);
}

%end

%hook SBIconController

- (NSUInteger)maxRowCountForListInRootFolderWithInterfaceOrientation:(NSInteger)orientation {
    if (RFGridCurrent().enabled) return RFGridRows(orientation);
    return %orig;
}

- (NSUInteger)maxColCountForListInRootFolderWithInterfaceOrientation:(NSInteger)orientation {
    if (RFGridCurrent().enabled) return RFGridColumns(orientation);
    return %orig;
}

- (void)_performInitialLayoutWithOrientation:(NSInteger)orientation {
    %orig;
    dispatch_async(dispatch_get_main_queue(), ^{
        RFIconMeasure();
        if (RFGridCurrent().enabled || RFIconSizeActive()) RFGridApply(RFGridCurrent().enabled);
    });
}

%end

%end

%ctor {
    if (!RFIsSpringBoard()) return;
    RFTrace("ctor start");
    RFIconSizeLoad();
    RFGridLoad();
    %init(Grid);
    RFOnPreferencesChange(^{
        dispatch_async(dispatch_get_main_queue(), ^{
            RFGridReload();
        });
    });
    RFTrace("ctor done");
}
