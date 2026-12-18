// Settings section "YTPlusExtras" in YouTube's settings: one switch per feature.
// With YouGroupSettings it appears under "Tweaks" (also with MaxTubeSections), otherwise in the main settings list.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static const NSInteger XSection = 'ytpx';

@interface YTSettingsSectionItem : NSObject
+ (instancetype)itemWithTitle:(NSString *)title titleDescription:(NSString *)desc accessibilityIdentifier:(NSString *)axid detailTextBlock:(id)detail selectBlock:(BOOL (^)(id cell, NSUInteger arg))select;
+ (instancetype)switchItemWithTitle:(NSString *)title titleDescription:(NSString *)desc accessibilityIdentifier:(NSString *)axid switchOn:(BOOL)on switchBlock:(BOOL (^)(id cell, BOOL enabled))block settingItemId:(int)itemId;
+ (instancetype)checkmarkItemWithTitle:(NSString *)title titleDescription:(NSString *)desc selectBlock:(BOOL (^)(id cell, NSUInteger arg))select;
@end
@interface YTSettingsPickerViewController : UIViewController
- (instancetype)initWithNavTitle:(NSString *)title pickerSectionTitle:(NSString *)sectionTitle rows:(NSArray *)rows selectedItemIndex:(NSUInteger)index parentResponder:(id)responder;
@end
@interface YTIIcon : NSObject
@property (nonatomic, assign) int iconType;
@end
@interface YTSettingsViewController : UIViewController
- (void)setSectionItems:(NSMutableArray *)items forCategory:(NSInteger)category title:(NSString *)title icon:(YTIIcon *)icon titleDescription:(NSString *)desc headerHidden:(BOOL)hidden;
- (void)pushViewController:(UIViewController *)controller;
- (void)reloadData;
@end
@interface YTSettingsGroupData : NSObject
@property (nonatomic, assign) NSInteger type;
+ (NSMutableArray <NSNumber *> *)tweaks;
@end
@interface YTSettingsSectionItemManager : NSObject
- (id)parentResponder;
- (void)updateYTPlusExtrasSectionWithEntry:(id)entry;
@end

static BOOL XGerman(void) { return [[[NSLocale preferredLanguages] firstObject] hasPrefix:@"de"]; }
#define T(en, de) (XGerman() ? de : en)

static BOOL XBool(NSString *key) {
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return v ? [v boolValue] : YES;
}
static NSInteger XInt(NSString *key, NSInteger fallback) {
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return v ? [v integerValue] : fallback;
}

// A row that shows the current choice and opens YouTube's own picker with one checkmark row per choice.
static YTSettingsSectionItem *XPickerItem(YTSettingsSectionItemManager *manager, YTSettingsViewController *controller, NSString *title, NSString *desc,
                                          NSString *key, NSInteger fallback, NSArray <NSString *> *names, NSArray <NSNumber *> *values) {
    Class Item = %c(YTSettingsSectionItem);
    return [Item itemWithTitle:title titleDescription:desc accessibilityIdentifier:nil
        detailTextBlock:^NSString *{
            NSInteger current = XInt(key, fallback);
            NSUInteger i = [values indexOfObject:@(current)];
            return i == NSNotFound ? @(current).stringValue : names[i];
        }
        selectBlock:^BOOL (id cell, NSUInteger arg) {
            NSMutableArray *rows = [NSMutableArray array];
            for (NSUInteger i = 0; i < names.count; i++) {
                NSInteger value = values[i].integerValue;
                [rows addObject:[Item checkmarkItemWithTitle:names[i] titleDescription:nil selectBlock:^BOOL (id c, NSUInteger a) {
                    [[NSUserDefaults standardUserDefaults] setInteger:value forKey:key];
                    [controller reloadData];
                    return YES;
                }]];
            }
            NSUInteger selected = [values indexOfObject:@(XInt(key, fallback))];
            YTSettingsPickerViewController *picker = [[%c(YTSettingsPickerViewController) alloc] initWithNavTitle:title pickerSectionTitle:nil rows:rows
                selectedItemIndex:(selected == NSNotFound ? 0 : selected) parentResponder:[manager parentResponder]];
            [controller pushViewController:picker];
            return YES;
        }];
}

static BOOL XHasGroupSettings(void) { return class_getClassMethod(objc_getClass("YTSettingsGroupData"), @selector(tweaks)) != NULL; }

%hook YTSettingsGroupData
- (NSArray <NSNumber *> *)orderedCategories {
    if (self.type != 1 || XHasGroupSettings()) return %orig;
    NSMutableArray *categories = [%orig mutableCopy];
    if (![categories containsObject:@(XSection)]) [categories insertObject:@(XSection) atIndex:0];
    return categories;
}
%end

%hook YTAppSettingsPresentationData
+ (NSArray <NSNumber *> *)settingsCategoryOrder {
    NSArray *order = %orig;
    NSUInteger index = [order indexOfObject:@(1)];
    if (index == NSNotFound || [order containsObject:@(XSection)]) return order;
    NSMutableArray *mutableOrder = [order mutableCopy];
    [mutableOrder insertObject:@(XSection) atIndex:index + 1];
    return mutableOrder;
}
%end

%hook YTSettingsSectionItemManager
%new(v@:@)
- (void)updateYTPlusExtrasSectionWithEntry:(id)entry {
    Class Item = %c(YTSettingsSectionItem);
    NSMutableArray *items = [NSMutableArray array];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

    [items addObject:[Item switchItemWithTitle:T(@"Search button on Home", @"Lupe auf Home")
        titleDescription:T(@"Shows the search button in the top bar again (YouTube 21.50 moved it to the You tab).", @"Zeigt die Lupe oben rechts wieder an (YouTube 21.50 hat sie in den Du-Bereich verschoben).")
        accessibilityIdentifier:nil switchOn:XBool(@"YTXSearchButton")
        switchBlock:^BOOL (id cell, BOOL enabled) { [defaults setBool:enabled forKey:@"YTXSearchButton"]; return YES; }
        settingItemId:0]];

    id block = [defaults objectForKey:@"YTXShortsPingBlock"];
    [items addObject:[Item switchItemWithTitle:T(@"Keep Shorts out of history", @"Shorts nicht in den Verlauf")
        titleDescription:T(@"Watched Shorts are not added to your watch history (on all devices). Your view is then not counted for the creator.", @"Angesehene Shorts kommen nicht mehr in deinen Wiedergabeverlauf (auf allen Geräten). Dein Aufruf zählt dann beim Ersteller nicht als View.")
        accessibilityIdentifier:nil switchOn:(block ? [block integerValue] > 0 : YES)
        switchBlock:^BOOL (id cell, BOOL enabled) { [defaults setInteger:enabled ? 1 : 0 forKey:@"YTXShortsPingBlock"]; return YES; }
        settingItemId:0]];

    [items addObject:[Item switchItemWithTitle:T(@"Hide Shorts in history", @"Shorts im Verlauf ausblenden")
        titleDescription:T(@"Hides the Shorts shelves of older days in the History page.", @"Blendet die Shorts-Reihen älterer Tage auf der Verlaufsseite aus.")
        accessibilityIdentifier:nil switchOn:XBool(@"YTXHideHistoryShorts")
        switchBlock:^BOOL (id cell, BOOL enabled) { [defaults setBool:enabled forKey:@"YTXHideHistoryShorts"]; return YES; }
        settingItemId:0]];

    YTSettingsViewController *controller = [self valueForKey:@"_settingsViewControllerDelegate"];

    NSArray *sideNames = @[T(@"Off", @"Aus"), T(@"Brightness", @"Helligkeit"), T(@"Volume", @"Lautstärke")];
    NSArray *sideValues = @[@0, @1, @2];
    NSString *sideDesc = T(@"Swipe up or down at the edge of the player. Turn off the side gestures of YouTube Plus so they do not react twice.",
                           @"Am Rand des Players hoch- oder runterwischen. Die Seitengesten von YouTube Plus dabei aus lassen, sonst reagieren beide.");
    [items addObject:XPickerItem(self, controller, T(@"Left side gesture", @"Seitengeste links"), sideDesc, @"YTXGestureLeft", 1, sideNames, sideValues)];
    [items addObject:XPickerItem(self, controller, T(@"Right side gesture", @"Seitengeste rechts"), nil, @"YTXGestureRight", 2, sideNames, sideValues)];
    NSMutableArray *zoneNames = [NSMutableArray array], *zoneValues = [NSMutableArray array];
    for (NSInteger percent = 5; percent <= 40; percent += 5) {
        [zoneValues addObject:@(percent)];
        [zoneNames addObject:percent == 20 ? [NSString stringWithFormat:@"%ld %% (%@)", (long)percent, T(@"default", @"Standard")]
                                           : [NSString stringWithFormat:@"%ld %%", (long)percent]];
    }
    [items addObject:XPickerItem(self, controller, T(@"Side gesture zone", @"Breite der Wischzone"),
        T(@"Width of each side zone in percent of the player.", @"Breite jeder Randzone in Prozent der Player-Breite."), @"YTXGestureZone", 20, zoneNames, zoneValues)];

    YTIIcon *icon = [%c(YTIIcon) new];
    icon.iconType = 530; // YT_TUNE
    [controller setSectionItems:items forCategory:XSection title:@"YTPlusExtras" icon:icon titleDescription:nil headerHidden:NO];
}

- (void)updateSectionForCategory:(NSUInteger)category withEntry:(id)entry {
    if (category == XSection) { [self updateYTPlusExtrasSectionWithEntry:entry]; return; }
    %orig;
}
%end

// YouGroupSettings shows the categories of +[YTSettingsGroupData tweaks] under "Tweaks".
// MaxTubeSections hooks that method and returns a new copy on every call, so the category
// is added to whatever the method returns, every time.
%group XGroupSettings
%hook YTSettingsGroupData
+ (NSMutableArray <NSNumber *> *)tweaks {
    NSMutableArray *tweaks = %orig;
    if ([tweaks isKindOfClass:[NSMutableArray class]] && ![tweaks containsObject:@(XSection)]) [tweaks addObject:@(XSection)];
    return tweaks;
}
%end
%end

%ctor {
    %init;
    // +tweaks is added by YouGroupSettings; hook it once all dylibs are loaded.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (XHasGroupSettings()) %init(XGroupSettings);
    });
}
