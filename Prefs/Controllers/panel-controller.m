#import "panel-controller.h"
#import "shared.h"

static BOOL RFIsSwitch(PSSpecifier *specifier) {
    id value = [specifier propertyForKey:@"default"];
    return value && CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
}

static BOOL RFMasterIsOn(NSArray *specifiers, NSString *master) {
    BOOL fallback = NO;
    for (PSSpecifier *specifier in specifiers) {
        if ([[specifier propertyForKey:@"key"] isEqualToString:master]) {
            fallback = [[specifier propertyForKey:@"default"] boolValue];
            break;
        }
    }
    return RFBoolPreference(master, fallback);
}

@implementation RFPanelListController

- (NSString *)plistName {
    return [self.specifier propertyForKey:@"panel"];
}

- (NSArray *)buildSpecifiers {
    NSArray *specifiers = [super buildSpecifiers];
    for (PSSpecifier *specifier in specifiers) {
        NSString *master = [specifier propertyForKey:@"disabledWhenOn"];
        if (master) {
            [specifier setProperty:@(!RFMasterIsOn(specifiers, master)) forKey:@"enabled"];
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
        NSString *master = [specifier propertyForKey:@"disabledWhenOn"];
        if (!master) continue;
        NSString *key = [specifier propertyForKey:@"key"];
        BOOL locked = RFMasterIsOn(self.specifiers, master);
        if (key && RFIsSwitch(specifier) && locked && RFBoolPreference(key, NO)) {
            CFPreferencesSetAppValue((__bridge CFStringRef)key, kCFBooleanFalse, RF_PREFS_DOMAIN);
            CFPreferencesAppSynchronize(RF_PREFS_DOMAIN);
            RFPostReload();
            [self reloadSpecifier:specifier];
        }
        if ([[specifier propertyForKey:@"enabled"] boolValue] == locked) {
            [specifier setProperty:@(!locked) forKey:@"enabled"];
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
