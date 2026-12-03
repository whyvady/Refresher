#import "panel-controller.h"
#import "shared.h"

static BOOL RFIsSwitch(PSSpecifier *specifier) {
    id value = [specifier propertyForKey:@"default"];
    return value && CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
}

static BOOL RFIsDependent(PSSpecifier *specifier) {
    return [specifier propertyForKey:@"disabledWhenOn"] != nil || [specifier propertyForKey:@"enabledWhenOn"] != nil;
}

static BOOL RFRequirementMet(PSSpecifier *specifier) {
    NSString *key = [specifier propertyForKey:@"enabledWhenOn"];
    if (!key) return YES;
    return RFBoolPreference(key, [[specifier propertyForKey:@"enabledWhenOnDefault"] boolValue]);
}

static BOOL RFSwitchIsOn(NSArray *specifiers, NSString *key) {
    for (PSSpecifier *specifier in specifiers) {
        if (![[specifier propertyForKey:@"key"] isEqualToString:key]) continue;
        if (!RFRequirementMet(specifier)) return NO;
        return RFBoolPreference(key, [[specifier propertyForKey:@"default"] boolValue]);
    }
    return RFBoolPreference(key, NO);
}

static BOOL RFSpecifierEnabled(NSArray *specifiers, PSSpecifier *specifier) {
    if (!RFRequirementMet(specifier)) return NO;
    NSString *master = [specifier propertyForKey:@"disabledWhenOn"];
    return !master || !RFSwitchIsOn(specifiers, master);
}

@implementation RFPanelListController

- (NSString *)plistName {
    return [self.specifier propertyForKey:@"panel"];
}

- (NSArray *)buildSpecifiers {
    NSArray *specifiers = [super buildSpecifiers];
    for (PSSpecifier *specifier in specifiers) {
        if (RFIsDependent(specifier)) {
            [specifier setProperty:@(RFSpecifierEnabled(specifiers, specifier)) forKey:@"enabled"];
        }
    }
    return specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Reset"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(confirmReset)];
}

- (void)updateDependents {
    for (PSSpecifier *specifier in self.specifiers) {
        if (!RFIsDependent(specifier)) continue;
        BOOL enabled = RFSpecifierEnabled(self.specifiers, specifier);
        NSString *key = [specifier propertyForKey:@"key"];
        BOOL fallback = [[specifier propertyForKey:@"default"] boolValue];
        if (!enabled && key && RFIsSwitch(specifier) && RFBoolPreference(key, fallback)) {
            CFPreferencesSetAppValue((__bridge CFStringRef)key, kCFBooleanFalse, RF_PREFS_DOMAIN);
            CFPreferencesAppSynchronize(RF_PREFS_DOMAIN);
            RFPostReload();
            [self reloadSpecifier:specifier];
        }
        if ([[specifier propertyForKey:@"enabled"] boolValue] != enabled) {
            [specifier setProperty:@(enabled) forKey:@"enabled"];
            [self reloadSpecifier:specifier];
        }
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self updateDependents];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    [super setPreferenceValue:value specifier:specifier];
    [self updateDependents];
}

- (NSArray *)resetKeys {
    NSMutableSet *keys = [NSMutableSet set];
    for (PSSpecifier *specifier in self.specifiers) {
        NSString *key = [specifier propertyForKey:@"key"];
        if (key) [keys addObject:key];
    }
    NSArray *prefixes = [self.specifier propertyForKey:@"prefixes"];
    if (prefixes.count) {
        NSArray *stored = CFBridgingRelease(CFPreferencesCopyKeyList(RF_PREFS_DOMAIN, kCFPreferencesCurrentUser,
                                                                    kCFPreferencesAnyHost));
        for (NSString *key in stored) {
            for (NSString *prefix in prefixes) {
                if ([key hasPrefix:prefix]) [keys addObject:key];
            }
        }
    }
    return keys.allObjects;
}

- (void)confirmReset {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Reset Settings"
                                                                   message:@"All options in this section will return to their defaults."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Reset"
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *action) {
        [self reset];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)reset {
    for (NSString *key in [self resetKeys]) {
        CFPreferencesSetAppValue((__bridge CFStringRef)key, NULL, RF_PREFS_DOMAIN);
    }
    CFPreferencesAppSynchronize(RF_PREFS_DOMAIN);
    RFPostReload();
    [self reloadSpecifiers];
}

@end
