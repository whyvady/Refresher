#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

static NSString *const RFProbeFlag = @"/var/mobile/layout-probe.run";
static NSMutableString *RFProbeOut;

static void RFProbeLine(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);

static void RFProbeLine(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    [RFProbeOut appendFormat:@"%@\n", line];
}

static NSArray *RFProbeWords(void) {
    return @[@"scale", @"origin", @"center", @"capacity", @"maxicon", @"maxnumber", @"full", @"room",
             @"count", @"number", @"iconsize", @"imagesize", @"overflow", @"column", @"row", @"inset",
             @"padding", @"spacing", @"orientation"];
}

static NSSet *RFProbeFullClasses(void) {
    static NSSet *classes;
    static dispatch_once_t token;
    dispatch_once(&token, ^{
        classes = [NSSet setWithArray:@[@"SBIconListView", @"SBRootIconListView", @"SBIconListModel",
                                        @"SBFolder", @"SBRootFolder", @"SBRootFolderWithDock", @"SBIconModel"]];
    });
    return classes;
}

static NSArray *RFProbeBlocked(void) {
    return @[@"set", @"_set", @"update", @"_update", @"perform", @"reload", @"relayout", @"_relayout",
             @"remove", @"add", @"insert", @"move", @"reset", @"purge", @"clear", @"prepare",
             @"invalidate", @"animate", @"begin", @"end", @"cancel", @"layout", @"_layout",
             @"init", @"new", @"copy", @"mutablecopy", @"dealloc", @"retain", @"release", @"autorelease"];
}

static BOOL RFProbeContains(NSString *name, NSArray *words) {
    NSString *lower = name.lowercaseString;
    for (NSString *word in words) {
        if ([lower containsString:word]) return YES;
    }
    return NO;
}

static BOOL RFProbePrefixed(NSString *name, NSArray *prefixes) {
    NSString *lower = name.lowercaseString;
    for (NSString *prefix in prefixes) {
        if ([lower hasPrefix:prefix]) return YES;
    }
    return NO;
}

static BOOL RFProbeIsSB(Class cls) {
    return [NSStringFromClass(cls) hasPrefix:@"SB"];
}

static id RFProbeValue(id object, NSString *key) {
    if (!object) return nil;
    @try {
        return [object valueForKey:key];
    } @catch (NSException *exception) {
        return nil;
    }
}

static BOOL RFProbeSupported(const char *type) {
    if (!type || !type[0]) return NO;
    if (strchr("cCBsSiIlLqQfd", type[0])) return YES;
    if (type[0] != '{') return NO;
    NSUInteger size = 0;
    NSGetSizeAndAlignment(type, &size, NULL);
    return size > 0 && size <= 64;
}

static NSString *RFProbeScalar(const char *type, const void *p) {
    switch (type[0]) {
        case 'c': return [NSString stringWithFormat:@"%d", *(const signed char *)p];
        case 'C': return [NSString stringWithFormat:@"%u", *(const unsigned char *)p];
        case 'B': return *(const bool *)p ? @"YES" : @"NO";
        case 's': return [NSString stringWithFormat:@"%d", *(const short *)p];
        case 'S': return [NSString stringWithFormat:@"%u", *(const unsigned short *)p];
        case 'i':
        case 'l': return [NSString stringWithFormat:@"%d", *(const int *)p];
        case 'I':
        case 'L': return [NSString stringWithFormat:@"%u", *(const unsigned int *)p];
        case 'q': return [NSString stringWithFormat:@"%lld", *(const long long *)p];
        case 'Q': return [NSString stringWithFormat:@"%llu", *(const unsigned long long *)p];
        case 'f': return [NSString stringWithFormat:@"%g", *(const float *)p];
        case 'd': return [NSString stringWithFormat:@"%g", *(const double *)p];
        default: break;
    }
    if (strcmp(type, @encode(CGSize)) == 0) return NSStringFromCGSize(*(const CGSize *)p);
    if (strcmp(type, @encode(CGPoint)) == 0) return NSStringFromCGPoint(*(const CGPoint *)p);
    if (strcmp(type, @encode(CGRect)) == 0) return NSStringFromCGRect(*(const CGRect *)p);
    if (strcmp(type, @encode(UIEdgeInsets)) == 0) return NSStringFromUIEdgeInsets(*(const UIEdgeInsets *)p);
    if (type[0] == '{') {
        NSUInteger size = 0;
        NSGetSizeAndAlignment(type, &size, NULL);
        if (size == 0 || size > 64) return nil;
        NSMutableString *hex = [NSMutableString stringWithFormat:@"%s bytes:", type];
        for (NSUInteger i = 0; i < size; i++) [hex appendFormat:@" %02x", ((const uint8_t *)p)[i]];
        return hex;
    }
    return nil;
}

static void RFProbeInvoke(id object, Class cls, Method method, BOOL meta) {
    NSString *name = NSStringFromSelector(method_getName(method));
    if (RFProbePrefixed(name, RFProbeBlocked())) return;
    unsigned int args = method_getNumberOfArguments(method);
    if (args != 2 && args != 3) return;
    char *returnType = method_copyReturnType(method);
    NSString *retType = returnType ? [NSString stringWithUTF8String:returnType] : @"";
    free(returnType);
    if (!RFProbeSupported(retType.UTF8String)) return;
    NSArray *values = @[@(-1)];
    char argType = 0;
    if (args == 3) {
        char *arg = method_copyArgumentType(method, 2);
        argType = arg ? arg[0] : 0;
        free(arg);
        BOOL integer = argType && strchr("iIlLqQ", argType) && [name.lowercaseString containsString:@"orientation"];
        if (!integer) return;
        values = @[@1, @2, @3, @4];
    }
    id target = meta ? (id)[object class] : object;
    for (NSNumber *value in values) {
        NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        if (!signature) return;
        NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
        invocation.target = target;
        invocation.selector = method_getName(method);
        if (args == 3) {
            if (strchr("iIlL", argType)) {
                int number = value.intValue;
                [invocation setArgument:&number atIndex:2];
            } else {
                NSInteger number = value.integerValue;
                [invocation setArgument:&number atIndex:2];
            }
        }
        NSString *result = nil;
        @try {
            [invocation invoke];
            uint8_t buffer[64] __attribute__((aligned(16))) = {0};
            [invocation getReturnValue:buffer];
            result = RFProbeScalar(retType.UTF8String, buffer);
        } @catch (NSException *exception) {
            result = @"exception";
        }
        NSString *argument = args == 3 ? [NSString stringWithFormat:@" (%@)", value] : @"";
        RFProbeLine(@"  call %@[%@ %@]%@ = %@", meta ? @"+" : @"-", NSStringFromClass(cls), name, argument, result ?: @"?");
    }
}

static void RFProbeMethods(Class cls, id object) {
    BOOL full = [RFProbeFullClasses() containsObject:NSStringFromClass(cls)];
    for (int meta = 0; meta < 2; meta++) {
        Class target = meta ? object_getClass(cls) : cls;
        unsigned int count = 0;
        Method *methods = class_copyMethodList(target, &count);
        for (unsigned int i = 0; i < count; i++) {
            NSString *name = NSStringFromSelector(method_getName(methods[i]));
            BOOL match = RFProbeContains(name, RFProbeWords());
            if (!full && !match) continue;
            RFProbeLine(@"  %@[%@ %@] %s", meta ? @"+" : @"-", NSStringFromClass(cls), name, method_getTypeEncoding(methods[i]));
            if (match) RFProbeInvoke(object, cls, methods[i], meta);
        }
        free(methods);
    }
}

static void RFProbeObject(id object, int depth, NSString *indent, NSHashTable *seen) {
    if (!object || [seen containsObject:object]) return;
    [seen addObject:object];
    RFProbeLine(@"%@object %@ %p", indent, NSStringFromClass([object class]), object);
    NSArray *recursion = @[@"layout", @"metric", @"config", @"grid", @"model", @"provider"];
    for (Class cls = [object class]; cls && RFProbeIsSB(cls); cls = class_getSuperclass(cls)) {
        unsigned int count = 0;
        Ivar *ivars = class_copyIvarList(cls, &count);
        for (unsigned int i = 0; i < count; i++) {
            const char *type = ivar_getTypeEncoding(ivars[i]);
            const char *rawName = ivar_getName(ivars[i]);
            if (!type || !rawName) continue;
            NSString *name = [NSString stringWithUTF8String:rawName];
            if (type[0] == '@') {
                id value = object_getIvar(object, ivars[i]);
                NSString *text = value ? NSStringFromClass([value class]) : @"nil";
                if ([value isKindOfClass:[NSNumber class]] || [value isKindOfClass:[NSString class]]) {
                    text = [NSString stringWithFormat:@"%@ %@", text, value];
                } else if ([value isKindOfClass:[NSArray class]] || [value isKindOfClass:[NSSet class]] || [value isKindOfClass:[NSDictionary class]]) {
                    text = [NSString stringWithFormat:@"%@ count=%lu", text, (unsigned long)[value count]];
                }
                RFProbeLine(@"%@  %@.%@ = %@", indent, NSStringFromClass(cls), name, text);
                if (depth > 0 && value && RFProbeIsSB([value class]) && RFProbeContains(name, recursion)) {
                    RFProbeObject(value, depth - 1, [indent stringByAppendingString:@"    "], seen);
                }
            } else if (RFProbeSupported(type)) {
                const void *address = (const uint8_t *)(__bridge void *)object + ivar_getOffset(ivars[i]);
                RFProbeLine(@"%@  %@.%@ (%s) = %@", indent, NSStringFromClass(cls), name, type, RFProbeScalar(type, address) ?: @"?");
            }
        }
        free(ivars);
    }
}

static void RFProbeGeometry(UIView *view) {
    RFProbeLine(@"iconview %@ frame=%@ bounds=%@ center=%@ transform=%@ superview=%@ scale=%@ icon=%@",
                NSStringFromClass([view class]), NSStringFromCGRect(view.frame), NSStringFromCGRect(view.bounds),
                NSStringFromCGPoint(view.center), NSStringFromCGAffineTransform(view.transform),
                NSStringFromClass([view.superview class]), RFProbeValue(view, @"iconContentScale"),
                RFProbeValue(RFProbeValue(view, @"icon"), @"leafIdentifier"));
}

static void RFProbeLists(id folder) {
    NSArray *lists = RFProbeValue(folder, @"lists");
    if (![lists isKindOfClass:[NSArray class]]) {
        RFProbeLine(@"lists unavailable");
        return;
    }
    RFProbeLine(@"lists count=%lu", (unsigned long)lists.count);
    for (id list in lists) {
        RFProbeLine(@"  list %@ maxIconCount=%@ numberOfIcons=%@ icons=%@", NSStringFromClass([list class]),
                    RFProbeValue(list, @"maxIconCount"), RFProbeValue(list, @"numberOfIcons"),
                    RFProbeValue(RFProbeValue(list, @"icons"), @"count"));
    }
}

static void RFProbeWalk(UIView *view, NSMutableArray *found) {
    NSString *name = NSStringFromClass([view class]);
    if ([name containsString:@"IconListView"] || [name containsString:@"FolderView"] || [name containsString:@"IconView"]) [found addObject:view];
    for (UIView *subview in view.subviews) RFProbeWalk(subview, found);
}

static void RFProbeRun(void) {
    NSFileManager *manager = [NSFileManager defaultManager];
    if (![manager fileExistsAtPath:RFProbeFlag]) return;
    [manager removeItemAtPath:RFProbeFlag error:nil];
    RFProbeOut = [NSMutableString string];
    UIApplication *application = [UIApplication sharedApplication];
    NSInteger orientation = application.statusBarOrientation;
    RFProbeLine(@"orientation=%ld screen=%@", (long)orientation, NSStringFromCGRect([UIScreen mainScreen].bounds));
    NSMutableArray *objects = [NSMutableArray array];
    id controller = nil;
    Class controllerClass = NSClassFromString(@"SBIconController");
    SEL shared = NSSelectorFromString(@"sharedInstance");
    if ([controllerClass respondsToSelector:shared]) {
        controller = ((id (*)(id, SEL))objc_msgSend)(controllerClass, shared);
    }
    if (controller) [objects addObject:controller];
    for (UIWindow *window in application.windows) RFProbeWalk(window, objects);
    id iconModel = RFProbeValue(controller, @"model");
    if (iconModel) [objects addObject:iconModel];
    BOOL listsDone = NO;
    for (id object in [objects copy]) {
        if (![NSStringFromClass([object class]) isEqualToString:@"SBRootIconListView"]) continue;
        id model = RFProbeValue(object, @"model");
        if (model) [objects addObject:model];
        id folder = RFProbeValue(model, @"folder");
        if (!folder) continue;
        [objects addObject:folder];
        if (!listsDone) {
            RFProbeLists(folder);
            listsDone = YES;
        }
    }
    NSCountedSet *counts = [NSCountedSet set];
    NSMutableSet *listed = [NSMutableSet set];
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (id object in objects) {
        NSString *name = NSStringFromClass([object class]);
        [counts addObject:name];
        NSUInteger index = [counts countForObject:name];
        BOOL isView = [object isKindOfClass:[UIView class]];
        if (index <= 2) {
            RFProbeObject(object, 2, @"", seen);
            if (isView) {
                UIView *view = object;
                RFProbeLine(@"  frame=%@ superview=%@", NSStringFromCGRect(view.frame), NSStringFromClass([view.superview class]));
            }
        }
        if (isView && [name containsString:@"IconView"] && index <= 8) RFProbeGeometry(object);
        for (Class cls = [object class]; cls && RFProbeIsSB(cls); cls = class_getSuperclass(cls)) {
            NSString *className = NSStringFromClass(cls);
            if ([listed containsObject:className]) continue;
            [listed addObject:className];
            RFProbeLine(@"methods %@", className);
            RFProbeMethods(cls, object);
        }
    }
    NSString *path = [NSString stringWithFormat:@"/var/mobile/layout-probe2-%ld.txt", (long)orientation];
    [RFProbeOut writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:nil];
}

__attribute__((constructor)) static void RFProbeInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) {
            RFProbeRun();
        }];
    });
}
