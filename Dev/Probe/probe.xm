#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <CoreFoundation/CoreFoundation.h>

#define RF_LOG_PATH @"/var/mobile/refresher-probe.txt"

static BOOL gTrace = YES;

#pragma mark - Логирование (NSLog + файл)

static void RFLog(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);
static void RFLog(NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    CFStringRef cf = CFStringCreateWithFormatAndArguments(NULL, NULL, (__bridge CFStringRef)fmt, ap);
    va_end(ap);
    NSString *s = CFBridgingRelease(cf);

    NSLog(@"[RFProbe] %@", s);

    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:RF_LOG_PATH]) {
        [fm createFileAtPath:RF_LOG_PATH contents:nil attributes:nil];
    }
    NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:RF_LOG_PATH];
    [h seekToEndOfFile];
    [h writeData:[[s stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
    [h closeFile];
}

#pragma mark - Утилиты

static BOOL RFNameHas(id obj, const char *sub) {
    return strstr(object_getClassName(obj), sub) != NULL;
}

static const char *kKeywords[] = {
    "Badge", "Accessory", "Clock", "Timer", "Time", "Limit", "Hourglass",
    "Usage", "Alarm", "Recent", "Suggest", "Handoff", "Continuity",
    "Divider", "Downtime", "Restriction", NULL
};

static BOOL RFMatchesKeyword(id obj) {
    for (int i = 0; kKeywords[i]; i++) {
        if (RFNameHas(obj, kKeywords[i])) return YES;
    }
    return NO;
}

static BOOL RFInDock(UIView *v) {
    for (UIView *p = v; p; p = p.superview) {
        if (RFNameHas(p, "Dock")) return YES;
    }
    return NO;
}

static NSString *RFChain(UIView *v) {
    NSMutableArray *names = [NSMutableArray array];
    for (UIView *p = v; p; p = p.superview) {
        [names insertObject:NSStringFromClass([p class]) atIndex:0];
    }
    return [names componentsJoinedByString:@" > "];
}

static NSString *RFImageInfo(UIImage *img) {
    if (!img) return @"nil";
    NSString *asset = nil;
    @try {
        UIImageAsset *a = img.imageAsset;
        if (a && [a respondsToSelector:NSSelectorFromString(@"assetName")]) {
            asset = [a valueForKey:@"assetName"];
        }
    } @catch (__unused NSException *e) {}
    return [NSString stringWithFormat:@"%.0fx%.0f@%.0fx asset=%@ tmpl=%ld",
            img.size.width, img.size.height, img.scale, asset ?: @"?",
            (long)img.renderingMode];
}

static NSArray *RFAllWindows(void) {
    Class w = [UIWindow class];
    SEL s = NSSelectorFromString(@"allWindowsIncludingInternalWindows:onlyVisibleWindows:");
    if ([w respondsToSelector:s]) {
        NSArray *(*f)(id, SEL, BOOL, BOOL) = (NSArray *(*)(id, SEL, BOOL, BOOL))objc_msgSend;
        NSArray *r = f(w, s, YES, NO);
        if (r.count) return r;
    }
    return [UIApplication sharedApplication].windows;
}

static NSString *RFViewLine(UIView *v) {
    CGRect r = [v convertRect:v.bounds toView:nil];
    NSMutableString *x = [NSMutableString string];

    if ([v isKindOfClass:[UIImageView class]]) {
        [x appendFormat:@" image=[%@]", RFImageInfo(((UIImageView *)v).image)];
    }
    if ([v isKindOfClass:[UILabel class]]) {
        [x appendFormat:@" text=\"%@\"", ((UILabel *)v).text];
    }
    if ([v isKindOfClass:[UIButton class]]) {
        UIButton *b = (UIButton *)v;
        [x appendFormat:@" title=\"%@\" img=[%@]", [b titleForState:UIControlStateNormal],
         RFImageInfo([b imageForState:UIControlStateNormal])];
    }
    if (![v.layer isMemberOfClass:[CALayer class]]) {
        [x appendFormat:@" layer=%@", NSStringFromClass([v.layer class])];
    }
    if (v.layer.contents) [x appendString:@" hasContents"];
    if (v.layer.sublayers.count) [x appendFormat:@" sublayers=%lu", (unsigned long)v.layer.sublayers.count];
    if (v.backgroundColor) [x appendFormat:@" bg=%@", v.backgroundColor];
    if (v.accessibilityIdentifier) [x appendFormat:@" axId=%@", v.accessibilityIdentifier];
    if (v.accessibilityLabel) [x appendFormat:@" axLabel=%@", v.accessibilityLabel];

    return [NSString stringWithFormat:@"%@ %p frame=%@ hidden=%d alpha=%.2f%@",
            NSStringFromClass([v class]), v, NSStringFromCGRect(r),
            v.hidden, v.alpha, x];
}

#pragma mark - Детали классов

static void RFDumpClassDetails(Class c) {
    NSMutableArray *chain = [NSMutableArray array];
    for (Class k = c; k; k = class_getSuperclass(k)) {
        [chain addObject:NSStringFromClass(k)];
    }
    const char *img = class_getImageName(c);
    RFLog(@"=== CLASS %@  (image: %s)", [chain componentsJoinedByString:@" : "], img ?: "?");

    unsigned int n = 0;
    Ivar *iv = class_copyIvarList(c, &n);
    for (unsigned int i = 0; i < n; i++) {
        RFLog(@"    ivar %s  %s", ivar_getName(iv[i]), ivar_getTypeEncoding(iv[i]));
    }
    free(iv);

    Method *ms = class_copyMethodList(c, &n);
    for (unsigned int i = 0; i < n; i++) {
        RFLog(@"    -%s", sel_getName(method_getName(ms[i])));
    }
    free(ms);

    Method *cms = class_copyMethodList(object_getClass(c), &n);
    for (unsigned int i = 0; i < n; i++) {
        RFLog(@"    +%s", sel_getName(method_getName(cms[i])));
    }
    free(cms);
}

#pragma mark - Дамп дерева Dock

static void RFDumpTree(UIView *v, int depth, NSMutableSet *classes) {
    NSString *pad = [@"" stringByPaddingToLength:depth * 2 withString:@" " startingAtIndex:0];
    RFLog(@"%@%@", pad, RFViewLine(v));
    NSString *cn = NSStringFromClass([v class]);
    if (![cn hasPrefix:@"UI"] && ![cn hasPrefix:@"_UI"] && ![cn hasPrefix:@"CA"]) {
        [classes addObject:cn];
    }
    for (UIView *s in v.subviews) RFDumpTree(s, depth + 1, classes);
}

static void RFFindDocks(UIView *v, NSMutableArray *out) {
    if (RFNameHas(v, "Dock")) { [out addObject:v]; return; }
    for (UIView *s in v.subviews) RFFindDocks(s, out);
}

static void RFRunTree(void) {
    RFLog(@"\n########## TREE %@ ##########", [NSDate date]);
    NSMutableArray *docks = [NSMutableArray array];
    for (UIWindow *w in RFAllWindows()) RFFindDocks(w, docks);
    RFLog(@"found %lu dock root(s)", (unsigned long)docks.count);

    NSMutableSet *classes = [NSMutableSet set];
    for (UIView *d in docks) {
        RFLog(@"--- ROOT chain: %@", RFChain(d));
        RFDumpTree(d, 0, classes);
    }
    for (NSString *cn in [[classes allObjects] sortedArrayUsingSelector:@selector(compare:)]) {
        Class c = NSClassFromString(cn);
        if (c) RFDumpClassDetails(c);
    }
    RFLog(@"########## TREE END ##########");
}

#pragma mark - Поиск по ключевым словам во всех окнах

static void RFFindWalk(UIView *v) {
    if (RFMatchesKeyword(v)) {
        RFLog(@"MATCH %@\n      path: %@", RFViewLine(v), RFChain(v));
    }
    for (UIView *s in v.subviews) RFFindWalk(s);
}

static void RFRunFind(void) {
    RFLog(@"\n########## FIND %@ ##########", [NSDate date]);
    for (UIWindow *w in RFAllWindows()) {
        RFLog(@"--- WINDOW %@ %p level=%.0f hidden=%d", NSStringFromClass([w class]), w, w.windowLevel, w.hidden);
        RFFindWalk(w);
    }
    RFLog(@"########## FIND END ##########");
}

#pragma mark - Скан классов

static void RFRunClasses(void) {
    RFLog(@"\n########## CLASSES %@ ##########", [NSDate date]);
    static const char *keys[] = {
        "Dock", "Recent", "Suggest", "Handoff", "Accessory", "Badge", "Limit",
        "Downtime", "Hourglass", "Usage", "Clock", "AppTimer", "Restriction", NULL
    };
    unsigned int n = 0;
    Class *list = objc_copyClassList(&n);
    for (unsigned int i = 0; i < n; i++) {
        const char *name = class_getName(list[i]);
        for (int k = 0; keys[k]; k++) {
            if (strstr(name, keys[k])) {
                const char *img = class_getImageName(list[i]);
                const char *base = img ? strrchr(img, '/') : NULL;
                RFLog(@"class %s  [%s]", name, base ? base + 1 : (img ?: "?"));
                break;
            }
        }
    }
    free(list);
    RFLog(@"########## CLASSES END ##########");
}

#pragma mark - Трассировка добавления вьюх

%hook UIView
- (void)didMoveToSuperview {
    %orig;
    if (!gTrace || !self.superview) return;

    BOOL kw = RFMatchesKeyword(self);
    BOOL dock = RFInDock(self);
    if (!kw && !dock) return;

    RFLog(@"\n[TRACE] %@ %@\n   path: %@",
          kw ? @"KEYWORD" : @"DOCK", RFViewLine(self), RFChain(self));
    NSArray *bt = [NSThread callStackSymbols];
    NSUInteger last = MIN(bt.count, (NSUInteger)12);
    for (NSUInteger i = 2; i < last; i++) {
        RFLog(@"   bt %@", bt[i]);
    }
}
%end

#pragma mark - Триггеры (Darwin notifications)

static void RFNotify(CFNotificationCenterRef c, void *o, CFStringRef name,
                     const void *obj, CFDictionaryRef ui) {
    NSString *n = [(__bridge NSString *)name copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([n hasSuffix:@".tree"])         RFRunTree();
        else if ([n hasSuffix:@".find"])    RFRunFind();
        else if ([n hasSuffix:@".classes"]) RFRunClasses();
        else if ([n hasSuffix:@".trace"]) {
            gTrace = !gTrace;
            RFLog(@"trace = %d", gTrace);
        }
    });
}

%ctor {
    if (![[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.apple.springboard"]) return;

    CFNotificationCenterRef dc = CFNotificationCenterGetDarwinNotifyCenter();
    CFStringRef names[] = {
        CFSTR("com.refresher.probe.tree"),
        CFSTR("com.refresher.probe.find"),
        CFSTR("com.refresher.probe.classes"),
        CFSTR("com.refresher.probe.trace"),
    };
    for (int i = 0; i < 4; i++) {
        CFNotificationCenterAddObserver(dc, NULL, RFNotify, names[i], NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    RFLog(@"loaded in SpringBoard, trace=%d", gTrace);
}

#pragma mark - Триггеры через файлы (без notifyutil)

static dispatch_source_t gPoll;

static BOOL RFTakeFlag(NSString *name) {
    NSString *p = [@"/var/mobile/" stringByAppendingString:name];
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:p]) {
        [fm removeItemAtPath:p error:nil];
        return YES;
    }
    return NO;
}

__attribute__((constructor))
static void RFStartPoll(void) {
    if (![[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.apple.springboard"]) return;

    gPoll = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gPoll, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC),
                              1 * NSEC_PER_SEC, 100 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(gPoll, ^{
        if (RFTakeFlag(@"rf-tree"))    RFRunTree();
        if (RFTakeFlag(@"rf-find"))    RFRunFind();
        if (RFTakeFlag(@"rf-classes")) RFRunClasses();
        if (RFTakeFlag(@"rf-trace")) {
            gTrace = !gTrace;
            RFLog(@"trace = %d", gTrace);
        }
    });
    dispatch_resume(gPoll);
}

#pragma mark - ЭКСПЕРИМЕНТ: скрыть правую секцию Dock по флагу

static BOOL RFHideRecents(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath:@"/var/mobile/rf-hide-recents"];
}

%hook SBFloatingDockView
- (void)layoutSubviews {
    %orig;
    BOOL hide = RFHideRecents();
    NSArray *keys = @[@"_recentIconListView", @"_dividerView"];
    for (NSString *k in keys) {
        @try {
            id v = [(NSObject *)self valueForKey:k];
            if ([v isKindOfClass:[UIView class]]) {
                [(UIView *)v setHidden:hide];
            }
        } @catch (__unused NSException *e) {}
    }
}
%end

static dispatch_source_t gHidePoll;
static BOOL gLastHide = NO;

static void RFRelayoutDocks(UIView *v) {
    if (RFNameHas(v, "FloatingDockView")) {
        [v setNeedsLayout];
        return;
    }
    for (UIView *s in v.subviews) RFRelayoutDocks(s);
}

__attribute__((constructor))
static void RFStartHidePoll(void) {
    if (![[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.apple.springboard"]) return;
    gHidePoll = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gHidePoll, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC),
                              1 * NSEC_PER_SEC, 100 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(gHidePoll, ^{
        BOOL now = RFHideRecents();
        if (now != gLastHide) {
            gLastHide = now;
            for (UIWindow *w in RFAllWindows()) RFRelayoutDocks(w);
        }
    });
    dispatch_resume(gHidePoll);
}

#pragma mark - Дамп классов по списку из файла (с type encoding)

static void RFDumpTyped(Class c) {
    NSMutableArray *chain = [NSMutableArray array];
    for (Class k = c; k; k = class_getSuperclass(k)) [chain addObject:NSStringFromClass(k)];
    RFLog(@"=== TCLASS %@", [chain componentsJoinedByString:@" : "]);

    unsigned int n = 0;
    Ivar *iv = class_copyIvarList(c, &n);
    for (unsigned int i = 0; i < n; i++) {
        RFLog(@"    ivar %s  %s", ivar_getName(iv[i]), ivar_getTypeEncoding(iv[i]));
    }
    free(iv);

    Method *ms = class_copyMethodList(c, &n);
    for (unsigned int i = 0; i < n; i++) {
        RFLog(@"    -%s   %s", sel_getName(method_getName(ms[i])), method_getTypeEncoding(ms[i]));
    }
    free(ms);

    Method *cms = class_copyMethodList(object_getClass(c), &n);
    for (unsigned int i = 0; i < n; i++) {
        RFLog(@"    +%s   %s", sel_getName(method_getName(cms[i])), method_getTypeEncoding(cms[i]));
    }
    free(cms);
}

static dispatch_source_t gDumpPoll;

__attribute__((constructor))
static void RFStartDumpPoll(void) {
    if (![[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.apple.springboard"]) return;
    gDumpPoll = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gDumpPoll, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC),
                              1 * NSEC_PER_SEC, 100 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(gDumpPoll, ^{
        NSString *p = @"/var/mobile/rf-dump-classes";
        if (![[NSFileManager defaultManager] fileExistsAtPath:p]) return;
        NSString *txt = [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil];
        [[NSFileManager defaultManager] removeItemAtPath:p error:nil];
        RFLog(@"\n########## DUMP START");
        for (NSString *line in [txt componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
            NSString *name = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (!name.length) continue;
            Class c = NSClassFromString(name);
            if (c) RFDumpTyped(c); else RFLog(@"=== no such class %@", name);
        }
        RFLog(@"########## DUMP END");
    });
    dispatch_resume(gDumpPoll);
}

#pragma mark - ЭКСПЕРИМЕНТ: игнорировать предложения приложений в Dock

static BOOL RFNoSuggest(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath:@"/var/mobile/rf-no-suggest"];
}

%hook SBFloatingDockSuggestionsModel
- (BOOL)_shouldProcessAppSuggestion:(id)suggestion {
    if (RFNoSuggest()) {
        RFLog(@"NOSUG _shouldProcessAppSuggestion -> NO (%@)", suggestion);
        return NO;
    }
    return %orig;
}
- (void)_performAppSuggestionChangedWithNewSuggestion:(id)suggestion {
    if (RFNoSuggest()) {
        RFLog(@"NOSUG _performAppSuggestionChanged skipped");
        return;
    }
    %orig;
}
- (void)_appSuggestionsChanged:(id)note {
    if (RFNoSuggest()) {
        RFLog(@"NOSUG _appSuggestionsChanged skipped");
        return;
    }
    %orig;
}
%end

%hook SBAppSuggestionManager
- (id)currentSuggestedApp {
    if (RFNoSuggest()) {
        RFLog(@"NOSUG currentSuggestedApp -> nil");
        return nil;
    }
    return %orig;
}
%end

#pragma mark - Поиск классов по подстрокам + дамп жестов и скроллов

static void RFGrepClasses(NSArray<NSString *> *subs) {
    unsigned int n = 0;
    Class *list = objc_copyClassList(&n);
    for (unsigned int i = 0; i < n; i++) {
        const char *name = class_getName(list[i]);
        const char *img = class_getImageName(list[i]);
        if (!img || !strstr(img, "SpringBoard")) continue;
        for (NSString *s in subs) {
            if (strcasestr(name, [s UTF8String])) {
                const char *base = strrchr(img, '/');
                RFLog(@"gclass %s  [%s]", name, base ? base + 1 : img);
                break;
            }
        }
    }
    free(list);
}

static void RFGestureWalk(UIView *v) {
    for (UIGestureRecognizer *g in v.gestureRecognizers) {
        NSMutableString *tg = [NSMutableString string];
        @try {
            NSArray *ts = [g valueForKey:@"_targets"];
            for (id t in ts) {
                id target = [t valueForKey:@"_target"];
                Ivar av = class_getInstanceVariable([t class], "_action");
                SEL act = NULL;
                if (av) act = *(SEL *)((char *)(__bridge void *)t + ivar_getOffset(av));
                [tg appendFormat:@" [%@ %@]", target ? NSStringFromClass([target class]) : @"nil",
                 act ? NSStringFromSelector(act) : @"?"];
            }
        } @catch (__unused NSException *e) {}
        id d = g.delegate;
        RFLog(@"GESTURE view=%@ %p gr=%@ %p enabled=%d delegate=%@ targets=%@\n      path: %@",
              NSStringFromClass([v class]), v, NSStringFromClass([g class]), g, g.enabled,
              d ? NSStringFromClass([d class]) : @"nil", tg, RFChain(v));
    }
    if ([v isKindOfClass:[UIScrollView class]]) {
        UIScrollView *s = (UIScrollView *)v;
        RFLog(@"SCROLL %@ %p offset=%@ size=%@ inset=%@ paging=%d bounces=%d scrollEnabled=%d delegate=%@\n      path: %@",
              NSStringFromClass([s class]), s, NSStringFromCGPoint(s.contentOffset),
              NSStringFromCGSize(s.contentSize), NSStringFromUIEdgeInsets(s.contentInset),
              s.pagingEnabled, s.bounces, s.scrollEnabled,
              s.delegate ? NSStringFromClass([(id)s.delegate class]) : @"nil", RFChain(v));
    }
    for (UIView *sub in v.subviews) RFGestureWalk(sub);
}

static dispatch_source_t gMiscPoll;

__attribute__((constructor))
static void RFStartMiscPoll(void) {
    if (![[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.apple.springboard"]) return;
    gMiscPoll = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gMiscPoll, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC),
                              1 * NSEC_PER_SEC, 100 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(gMiscPoll, ^{
        NSString *p = @"/var/mobile/rf-grep";
        if ([[NSFileManager defaultManager] fileExistsAtPath:p]) {
            NSString *txt = [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil];
            [[NSFileManager defaultManager] removeItemAtPath:p error:nil];
            NSMutableArray *subs = [NSMutableArray array];
            for (NSString *line in [txt componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
                NSString *t = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                if (t.length) [subs addObject:t];
            }
            RFLog(@"\n########## GREP START");
            RFGrepClasses(subs);
            RFLog(@"########## GREP END");
        }
        if (RFTakeFlag(@"rf-gestures")) {
            RFLog(@"\n########## GESTURES START");
            for (UIWindow *w in RFAllWindows()) {
                RFLog(@"--- WINDOW %@ %p level=%.0f hidden=%d", NSStringFromClass([w class]), w, w.windowLevel, w.hidden);
                RFGestureWalk(w);
            }
            RFLog(@"########## GESTURES END");
        }
    });
    dispatch_resume(gMiscPoll);
}
