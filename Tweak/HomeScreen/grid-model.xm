#import <objc/runtime.h>
#import "grid.h"
#import "icon-size.h"
#import "springboard.h"
#import "trace.h"

static const NSUInteger RFGridUnlimitedCapacity = 1000;

static void RFGridWriteCount(id object, const char *name, NSUInteger value) {
    Ivar ivar = class_getInstanceVariable([object class], name);
    if (!ivar) return;
    NSUInteger *slot = (NSUInteger *)((uint8_t *)(__bridge void *)object + ivar_getOffset(ivar));
    *slot = value;
}

static id<RFGridFolder> RFGridRootFolder(void) {
    SBIconController *controller = [%c(SBIconController) sharedInstance];
    if (!controller) return nil;
    id<RFGridIconModel> model = (id<RFGridIconModel>)[controller model];
    return [model rootFolder];
}

static void RFGridSetCapacity(id<RFGridFolder> folder, NSUInteger capacity) {
    RFGridWriteCount(folder, "_maxIconCountInLists", capacity);
    NSUInteger count = [folder listCount];
    for (NSUInteger index = 0; index < count; index++) {
        RFGridWriteCount([folder listAtIndex:index], "_maxIconCount", capacity);
    }
}

static void RFGridReflow(id<RFGridFolder> folder, NSUInteger capacity) {
    RFGridSetCapacity(folder, RFGridUnlimitedCapacity);
    for (NSUInteger index = 0; index < [folder listCount]; index++) {
        id<RFGridListModel> list = [folder listAtIndex:index];
        NSMutableArray *icons = [NSMutableArray array];
        for (id icon in list) [icons addObject:icon];
        if (icons.count <= capacity) continue;
        BOOL hasNext = index + 1 < [folder listCount];
        if (!hasNext && [folder listCount] >= [folder maxListCount]) break;
        id<RFGridListModel> next = hasNext ? [folder listAtIndex:index + 1] : [folder addEmptyList];
        if (!next) break;
        NSArray *overflow = [icons subarrayWithRange:NSMakeRange(capacity, icons.count - capacity)];
        for (id icon in overflow) [list removeIcon:icon];
        NSUInteger position = 0;
        for (id icon in overflow) {
            NSUInteger slot = position++;
            [next insertIcon:icon atIndex:&slot];
        }
    }
    RFGridSetCapacity(folder, capacity);
}

static void RFGridRefreshLists(UIView *view) {
    static Class listClass;
    static Class dockClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        listClass = NSClassFromString(@"SBRootIconListView");
        dockClass = NSClassFromString(@"SBDockIconListView");
    });
    if (listClass && [view isKindOfClass:listClass]) {
        if (dockClass && [view isKindOfClass:dockClass]) return;
        id<RFGridListView> list = (id<RFGridListView>)view;
        RFIconSizeSync(view, RFGridListOrientation(view), YES);
        [list setIconsNeedLayout];
        [list layoutIconsNow];
        return;
    }
    for (UIView *subview in view.subviews) RFGridRefreshLists(subview);
}

void RFGridApply(BOOL capacityChanged) {
    RFIconMeasure();
    RFTrace("apply capacityChanged=%d", (int)capacityChanged);
    SBIconController *controller = [%c(SBIconController) sharedInstance];
    if (!controller) return;
    if (capacityChanged) {
        id<RFGridFolder> folder = RFGridRootFolder();
        if (folder) RFGridReflow(folder, RFGridCapacity());
    }
    for (UIWindow *window in [UIApplication sharedApplication].windows) {
        RFGridRefreshLists(window);
    }
    [controller relayout];
    RFTrace("apply done");
}

void RFGridReload(void) {
    RFGridConfig previous = RFGridCurrent();
    BOOL sizeChanged = RFIconSizeLoad();
    RFGridLoad();
    RFGridConfig current = RFGridCurrent();
    if (!sizeChanged && !RFGridConfigsDiffer(previous, current)) return;
    RFGridApply(RFGridCapacityOf(previous) != RFGridCapacityOf(current));
}
