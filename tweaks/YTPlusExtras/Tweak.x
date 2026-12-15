// YTPlusExtras: small fixes for YouTube 21.50 with YouTube Plus
//  - Search: YouTube 21.50 hides the search button in the top bar on Home; show it again.
//  - Shorts in History: remove the Shorts shelves and Shorts entries from the watch history.
// Settings (NSUserDefaults, default on): YTXSearchButton, YTXHideHistoryShorts
#import <UIKit/UIKit.h>

#ifdef YTX_DEBUG
#import <os/log.h>
static void XLogLine(NSString *line) {
    os_log(OS_LOG_DEFAULT, "YTX: %{public}@", line);
    static NSFileHandle *fh; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches/ytx.log"];
        [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
        fh = [NSFileHandle fileHandleForWritingAtPath:path];
    });
    @synchronized(fh) { [fh writeData:[[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]]; }
}
#define XLog(fmt, ...) XLogLine([NSString stringWithFormat:fmt, ##__VA_ARGS__])
#else
#define XLog(fmt, ...) do {} while (0)
#endif

static BOOL XEnabled(NSString *key) {
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return v ? [v boolValue] : YES;
}

@interface YTRightNavigationButtons : UIView
@property (nonatomic, readonly) UIButton *searchButton;
@end

@interface YTInnerTubeCollectionViewController : UIViewController
@end

@interface YTIItemSectionRenderer : NSObject
@property (nonatomic, strong) NSMutableArray *contentsArray;
@end

// ---- Search button --------------------------------------------------------

%hook YTRightNavigationButtons
- (NSArray *)visibleButtons {
    NSArray *buttons = %orig;
    UIButton *search = self.searchButton;
    if (!XEnabled(@"YTXSearchButton") || !search || [buttons containsObject:search]) return buttons;
    search.hidden = NO;
    XLog(@"search button added (%lu other buttons)", (unsigned long)buttons.count);
    return [@[search] arrayByAddingObjectsFromArray:buttons];
}
- (void)layoutSubviews {
    %orig;
    UIButton *search = self.searchButton;
    if (XEnabled(@"YTXSearchButton") && search.hidden) search.hidden = NO;
}
%end

// ---- Shorts in History ----------------------------------------------------

// History puts each day into one item section: day header, Shorts shelf, videos.
// Only the Shorts entries are removed; the section stays so the header and chips keep working.
static NSArray *XFilterHistory(NSArray *sections) {
    if (!XEnabled(@"YTXHideHistoryShorts") || sections.count == 0) return sections;
    Class itemSection = NSClassFromString(@"YTIItemSectionRenderer");
    for (id section in sections) {
        if (![section isKindOfClass:itemSection]) continue;
        if (![[section description] containsString:@"history-shorts-shelf-item"]) continue;
        NSMutableArray *items = [section contentsArray];
        NSIndexSet *shorts = [items indexesOfObjectsPassingTest:^BOOL(id item, NSUInteger i, BOOL *stop) {
            NSString *d = [item description];
            return [d containsString:@"shorts_shelf.eml"] || ([d containsString:@"compact_video.eml"] && [d containsString:@"reel"]);
        }];
        if (shorts.count) {
            XLog(@"history: removed %lu of %lu items", (unsigned long)shorts.count, (unsigned long)items.count);
            [items removeObjectsAtIndexes:shorts];
        }
    }
    return sections;
}

%hook YTInnerTubeCollectionViewController
- (void)displaySectionsWithReloadingSectionControllerByRenderer:(id)renderer {
    XFilterHistory([self valueForKey:@"_sectionRenderers"]);
    %orig;
}
- (void)addSectionsFromArray:(NSArray *)array {
    %orig(XFilterHistory(array));
}
%end
