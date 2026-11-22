#import <objc/runtime.h>
#import "assets.h"
#import "corners.h"
#import "shared.h"

@protocol RFRootFolderView
- (BOOL)isOnTodayPage;
- (CGFloat)_scrollOffsetForPageAtIndex:(NSInteger)index;
- (void)setCurrentPageIndex:(NSInteger)index animated:(BOOL)animated;
- (void)dismissSpotlightIfVisible;
- (UIScrollView *)scrollView;
@end

static NSHashTable *RFRootViews;
static BOOL RFAdjusting;
static BOOL RFInsetActive;
static BOOL RFInsetReleasePending;

static BOOL RFHidden(NSString *key) {
    return !RFBoolPreference(key, YES);
}

static BOOL RFBounce(void) {
    return RFHidden(@"showToday") && RFBoolPreference(@"bounceFirstPage", NO);
}

static CGFloat RFEdge(id<RFRootFolderView> root) {
    return [root _scrollOffsetForPageAtIndex:0];
}

static UIView *RFTodayWrapper(id root) {
    Ivar ivar = class_getInstanceVariable([root class], "_searchableTodayWrapperView");
    return ivar ? object_getIvar(root, ivar) : nil;
}

static CGFloat RFWantedInset(id root) {
    if (!RFInsetActive || !RFBounce() || ![root respondsToSelector:@selector(_scrollOffsetForPageAtIndex:)]) return 0;
    return -RFEdge(root);
}

static void RFRefreshInset(id<RFRootFolderView> root) {
    UIScrollView *sv = [root scrollView];
    UIEdgeInsets inset = sv.contentInset;
    CGFloat want = RFWantedInset(root);
    if (fabs(inset.left - want) < 0.5) return;
    inset.left = want;
    CGPoint offset = sv.contentOffset;
    sv.contentInset = inset;
    if (sv.contentOffset.x != offset.x) sv.contentOffset = offset;
}

static void RFInsetWatch(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        BOOL busy = NO;
        for (id<RFRootFolderView> root in RFRootViews.allObjects) {
            UIScrollView *sv = [root scrollView];
            if (!sv) continue;
            if (sv.isTracking || sv.isDecelerating || sv.contentOffset.x < RFEdge(root) - 0.5) busy = YES;
        }
        if (busy) {
            RFInsetWatch();
            return;
        }
        RFInsetActive = NO;
        RFInsetReleasePending = NO;
        for (id<RFRootFolderView> root in RFRootViews.allObjects) {
            if ([root scrollView]) RFRefreshInset(root);
        }
    });
}

static void RFInsetBegin(id<RFRootFolderView> root) {
    if (!RFBounce()) return;
    RFInsetActive = YES;
    RFRefreshInset(root);
    if (RFInsetReleasePending) return;
    RFInsetReleasePending = YES;
    RFInsetWatch();
}

static BOOL RFOverscrolled(id root, UIScrollView *sv) {
    return !RFBoolPreference(@"showToday", YES) && sv.contentOffset.x < RFEdge(root) - 0.5;
}

%hook SBSearchScrollView

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gr {
    return RFHidden(@"showSearch") ? NO : %orig;
}

%end

%hook SBRootFolderView

- (void)didMoveToWindow {
    %orig;
    [RFRootViews addObject:self];
    if (RFHidden(@"showToday")) RFTodayWrapper(self).hidden = YES;
}

- (void)layoutSubviews {
    %orig;
    RFRefreshInset((id)self);
}

- (BOOL)todayViewControllerCanBeginInteractivePullToSearch:(id)vc {
    return RFHidden(@"showSearch") ? NO : %orig;
}

- (BOOL)allowsAutoscrollToTodayView {
    return RFHidden(@"showToday") ? NO : %orig;
}

- (CGFloat)_todayViewDockOffscreenProgress {
    return RFHidden(@"showToday") ? 0 : %orig;
}

- (CGFloat)_todayViewVisiblilityProgress {
    return RFHidden(@"showToday") ? 0 : %orig;
}

- (void)_animateViewsForScrollingToTodayView {
    if (!RFHidden(@"showToday")) %orig;
}

- (void)scrollViewDidScroll:(UIScrollView *)sv {
    if (RFAdjusting || !RFHidden(@"showToday")) { %orig; return; }
    CGFloat edge = RFEdge((id)self);
    if (sv.contentOffset.x >= edge - 0.5) { %orig; return; }
    if (RFBounce()) return;
    RFAdjusting = YES;
    sv.contentOffset = CGPointMake(edge, sv.contentOffset.y);
    RFAdjusting = NO;
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)sv {
    RFInsetBegin((id)self);
    if (!RFOverscrolled(self, sv)) %orig;
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)sv {
    if (!RFOverscrolled(self, sv)) %orig;
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)sv {
    if (!RFOverscrolled(self, sv)) %orig;
}

- (void)scrollViewWillEndDragging:(UIScrollView *)sv withVelocity:(CGPoint)v targetContentOffset:(CGPoint *)t {
    %orig;
    if (RFHidden(@"showToday")) {
        CGFloat edge = RFEdge((id)self);
        if (t->x < edge) t->x = edge;
    }
}

%end

%hook SBIconScrollView

- (void)setContentInset:(UIEdgeInsets)inset {
    CGFloat want = RFWantedInset(((UIScrollView *)self).delegate);
    if (want != 0) inset.left = want;
    %orig(inset);
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gr {
    BOOL ok = %orig;
    if (!ok || !RFHidden(@"showToday")) return ok;
    UIScrollView *sv = (UIScrollView *)self;
    id<RFRootFolderView> root = (id)sv.delegate;
    if (![(id)root respondsToSelector:@selector(_scrollOffsetForPageAtIndex:)]) return ok;
    if (sv.contentOffset.x > RFEdge(root) + 1) return ok;
    if ([gr isKindOfClass:[UISwipeGestureRecognizer class]])
        return !(((UISwipeGestureRecognizer *)gr).direction & UISwipeGestureRecognizerDirectionRight);
    if (!RFBounce() && [gr isKindOfClass:[UIPanGestureRecognizer class]] && gr.view == sv) {
        CGPoint v = [(UIPanGestureRecognizer *)gr velocityInView:sv];
        return v.x <= fabs(v.y);
    }
    return ok;
}

%end

static void RFApply(void) {
    for (id<RFRootFolderView> root in RFRootViews.allObjects) {
        BOOL today = RFHidden(@"showToday");
        RFTodayWrapper(root).hidden = today;
        if (RFHidden(@"showSearch")) [root dismissSpotlightIfVisible];
        if (today && [root isOnTodayPage]) [root setCurrentPageIndex:0 animated:NO];
        RFRefreshInset(root);
    }
}

%ctor {
    if (!RFIsSpringBoard()) return;
    RFRootViews = [NSHashTable weakObjectsHashTable];
    %init;
    RFOnPreferencesChange(^{
        dispatch_async(dispatch_get_main_queue(), ^{ RFApply(); });
    });
}
