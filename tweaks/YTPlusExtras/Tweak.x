// YTPlusExtras: small fixes for YouTube 21.50 with YouTube Plus
//  - Search: YouTube 21.50 hides the search button in the top bar on Home; show it again.
//  - Shorts in History: watched Shorts are not added to the watch history any more, and
//    Shorts shelves already in the history are hidden.
// Settings (NSUserDefaults): YTXSearchButton, YTXHideHistoryShorts (default on), YTXShortsPingBlock (0/1/2, default 1)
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
- (NSArray *)visibleButtons;
@end

@interface YTInnerTubeCollectionViewController : UIViewController
@end

@interface YTIItemSectionRenderer : NSObject
@property (nonatomic, strong) NSMutableArray *contentsArray;
@end

// ---- Search button --------------------------------------------------------

// Some pages (the You tab) already show YouTube's own search button as a server-driven
// button. Both carry the same localized label, so a match means: do not add a second one.
static BOOL XHasOtherSearch(NSArray *buttons, UIButton *search) {
    NSString *label = search.accessibilityLabel;
    if (!label.length) return NO;
    for (UIView *b in buttons)
        if (b != search && [b.accessibilityLabel isEqualToString:label]) return YES;
    return NO;
}

%hook YTRightNavigationButtons
- (NSArray *)visibleButtons {
    NSArray *buttons = %orig;
    UIButton *search = self.searchButton;
    if (!XEnabled(@"YTXSearchButton") || !search || [buttons containsObject:search] || XHasOtherSearch(buttons, search)) return buttons;
    search.hidden = NO;
#ifdef YTX_DEBUG
    NSMutableString *desc = [NSMutableString string];
    for (UIView *b in buttons) [desc appendFormat:@" [%@]", b.accessibilityLabel];
    XLog(@"search button added, others:%@", desc);
#endif
    return [@[search] arrayByAddingObjectsFromArray:buttons];
}
- (void)layoutSubviews {
    %orig;
    UIButton *search = self.searchButton;
    if (XEnabled(@"YTXSearchButton") && search.hidden && [[self visibleButtons] containsObject:search]) search.hidden = NO;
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


// ---- Shorts not added to the watch history --------------------------------
// YouTube adds a video to the watch history when the client sends its "playback" ping
// (/api/stats/playback). Every ping of a Short carries el=shortspage, so dropping that one
// ping keeps Shorts out of the history (tested on 21.50.4: a fresh Short with the ping
// dropped never showed up in History, one without did). Side effect: the view is not
// counted for the creator. YTXShortsPingBlock: 0 = off, 1 = drop the playback ping
// (default), 2 = also drop the watchtime pings.
static NSInteger XShortsBlockMode(void) {
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:@"YTXShortsPingBlock"];
    return v ? [v integerValue] : 1;
}
static BOOL XDropShortsPing(NSURLComponents *c) {
    NSInteger mode = XShortsBlockMode();
    if (mode <= 0 || !c) return NO;
    NSString *path = c.path ?: @"";
    BOOL playback = [path hasSuffix:@"/api/stats/playback"], watchtime = [path hasSuffix:@"/api/stats/watchtime"];
    if (!playback && !(watchtime && mode >= 2)) return NO;
    for (NSURLQueryItem *q in c.queryItems)
        if ([q.name isEqualToString:@"el"]) return [q.value isEqualToString:@"shortspage"];
    return NO;
}

%hook YTVSS2Controller
- (void)performSignedHTTPRequestWithComponents:(NSURLComponents *)c vssPingScenario:(int)scenario {
    if (XDropShortsPing(c)) { XLog(@"dropped %@", c.path); return; }
    XLog(@"sent %@ %@", c.path, [c.query containsString:@"el=shortspage"] ? @"short" : @"video");
    %orig;
}
%end

%hook YTVSS2PlaybackPingController
- (void)performSignedHTTPRequestWithComponents:(NSURLComponents *)c {
    if (XDropShortsPing(c)) { XLog(@"dropped %@", c.path); return; }
    %orig;
}
%end

