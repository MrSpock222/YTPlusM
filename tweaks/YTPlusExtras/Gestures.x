// Side gestures in YouTube's player: swipe up/down at the left or right edge to change
// brightness or volume. YouTube Plus 6.0.2 no longer installs its own side gestures with
// YouTube 21.50.4 (no hooks, no recognizer; see gesten-analyse/Bericht.md), so this adds
// them independently.
//
// How it works:
//  - One pan recognizer on YTMainAppVideoPlayerOverlayView. It fails at once when a touch
//    starts outside the side zones, on a control, on the progress bar, in a scroll view
//    or panel, with more than one finger, or in a small (mini) player.
//  - YouTube's own pans on the overlay and the views above it (fullscreen enter/exit,
//    vertical background pan, swipe-down to minimize) wait for it to fail
//    (requireGestureRecognizerToFail:; a delegate-only failure requirement was ignored on
//    21.50.4, all pans began together). Outside the zones it fails on touch-down, so the
//    middle of the player behaves exactly as before.
//  - Volume through a hidden MPVolumeView slider, brightness through the window's screen.
// Settings (NSUserDefaults): YTXGestureLeft / YTXGestureRight (0 off, 1 brightness,
// 2 volume; default 1 / 2), YTXGestureZone (zone width in percent of the player, 5-40, default 20).
#import <UIKit/UIKit.h>
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <MediaPlayer/MediaPlayer.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>

#ifdef YTX_DEBUG
#import <os/log.h>
static void GLogLine(NSString *line) {
    os_log(OS_LOG_DEFAULT, "YTX-G: %{public}@", line);
    static NSFileHandle *fh; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches/ytx_gestures.log"];
        [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
        fh = [NSFileHandle fileHandleForWritingAtPath:path];
    });
    @synchronized(fh) { [fh writeData:[[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]]; }
}
#define GLog(fmt, ...) GLogLine([NSString stringWithFormat:fmt, ##__VA_ARGS__])
#else
#define GLog(fmt, ...) do {} while (0)
#endif

@interface YTMainAppVideoPlayerOverlayView : UIView
- (BOOL)isFullscreen;
- (NSInteger)playerViewLayout;
@end

typedef NS_ENUM(NSInteger, XSideAction) { XSideOff = 0, XSideBrightness = 1, XSideVolume = 2 };

static NSInteger XGInt(NSString *key, NSInteger fallback) {
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return v ? [v integerValue] : fallback;
}
static XSideAction XSideActionFor(BOOL left) {
    NSInteger a = left ? XGInt(@"YTXGestureLeft", XSideBrightness) : XGInt(@"YTXGestureRight", XSideVolume);
    return (a == XSideBrightness || a == XSideVolume) ? (XSideAction)a : XSideOff;
}
static CGFloat XSideZoneFraction(void) {
    return MAX(5, MIN(45, XGInt(@"YTXGestureZone", 20))) / 100.0;
}

// ---- volume and brightness --------------------------------------------------

static const void *kXVolumeView = &kXVolumeView;
static const void *kXHud = &kXHud;
static const void *kXRecognizer = &kXRecognizer;
static const void *kXLinked = &kXLinked;

// MPVolumeView has to be in the window (not hidden, alpha > 0) for its slider to work and
// to keep the system volume HUD away; it sits far outside the visible area.
static UISlider *XVolumeSlider(UIView *host) {
    MPVolumeView *volumeView = objc_getAssociatedObject(host, kXVolumeView);
    if (!volumeView) {
        volumeView = [[MPVolumeView alloc] initWithFrame:CGRectMake(-3000, -3000, 120, 40)];
        volumeView.alpha = 0.01;
        volumeView.userInteractionEnabled = NO;
        [host addSubview:volumeView];
        objc_setAssociatedObject(host, kXVolumeView, volumeView, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UIView *v in volumeView.subviews)
        if ([v isKindOfClass:[UISlider class]]) return (UISlider *)v;
    return nil;
}

static UIScreen *XScreen(UIView *view) {
    UIScreen *screen = view.window.windowScene.screen;
    return screen ?: [UIScreen mainScreen];
}

static float XCurrentValue(XSideAction action, UIView *host) {
    if (action == XSideBrightness) return (float)XScreen(host).brightness;
    UISlider *slider = XVolumeSlider(host);
    float session = [AVAudioSession sharedInstance].outputVolume;
    GLog(@"volume: slider=%.3f session=%.3f", slider ? slider.value : -1.0f, session);
    return slider && fabsf(slider.value - session) < 0.02f ? slider.value : session;
}

static void XApplyValue(XSideAction action, UIView *host, float value) {
    if (action == XSideBrightness) { XScreen(host).brightness = value; return; }
    UISlider *slider = XVolumeSlider(host);
    if (!slider) { GLog(@"no volume slider"); return; }
    [slider setValue:value animated:NO];
    [slider sendActionsForControlEvents:UIControlEventValueChanged];
}

// ---- small HUD ----------------------------------------------------------------

@interface YTXSideHud : UIView
@property (nonatomic, strong) UIImageView *icon;
@property (nonatomic, strong) UIProgressView *bar;
@end

@implementation YTXSideHud
- (instancetype)init {
    if (!(self = [super initWithFrame:CGRectMake(0, 0, 190, 36)])) return nil;
    self.userInteractionEnabled = NO;
    self.alpha = 0;
    self.layer.cornerRadius = 18;
    self.clipsToBounds = YES;
    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
    blur.frame = self.bounds;
    blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:blur];
    _icon = [[UIImageView alloc] initWithFrame:CGRectMake(12, 8, 20, 20)];
    _icon.tintColor = UIColor.whiteColor;
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    [self addSubview:_icon];
    _bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    _bar.frame = CGRectMake(42, 16, 134, 4);
    _bar.progressTintColor = UIColor.whiteColor;
    _bar.trackTintColor = [UIColor colorWithWhite:1 alpha:0.25];
    [self addSubview:_bar];
    return self;
}
- (void)showAction:(XSideAction)action value:(float)value inView:(UIView *)host {
    NSString *symbol;
    if (action == XSideBrightness) symbol = value < 0.33f ? @"sun.min.fill" : @"sun.max.fill";
    else symbol = value <= 0.001f ? @"speaker.slash.fill" : (value < 0.5f ? @"speaker.wave.1.fill" : @"speaker.wave.3.fill");
    self.icon.image = [UIImage systemImageNamed:symbol];
    [self.bar setProgress:value animated:NO];
    if (self.superview != host) [host addSubview:self];
    [host bringSubviewToFront:self];
    CGFloat top = MAX(host.safeAreaInsets.top, 8) + 10;
    self.center = CGPointMake(CGRectGetMidX(host.bounds), top + CGRectGetHeight(self.bounds) / 2);
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(fadeOut) object:nil];
    if (self.alpha < 1) [UIView animateWithDuration:0.15 animations:^{ self.alpha = 1; }];
}
- (void)hideSoon {
    [self performSelector:@selector(fadeOut) withObject:nil afterDelay:0.8];
}
- (void)fadeOut {
    [UIView animateWithDuration:0.3 animations:^{ self.alpha = 0; }];
}
@end

// ---- recognizer -----------------------------------------------------------------

@interface YTXSidePanGestureRecognizer : UIPanGestureRecognizer
@property (nonatomic) XSideAction action;
@property (nonatomic) float startValue;
@property (nonatomic) float lastValue;
@end

// A small player (mini player, previews) keeps YouTube's own swipes.
static BOOL XPlayerLargeEnough(UIView *overlay) {
    if (!overlay.window) return NO;
    CGRect r = [overlay convertRect:overlay.bounds toView:nil];
    return r.size.width >= 280 && r.size.height >= 160;
}

// Touches on buttons, the progress bar, scroll views or panels inside the player are left alone.
static BOOL XTouchOnSomethingElse(UITouch *touch, UIView *overlay) {
    for (UIView *v = touch.view; v && v != overlay; v = v.superview) {
        if ([v isKindOfClass:[UIControl class]] || [v isKindOfClass:[UIScrollView class]]) return YES;
        NSString *name = NSStringFromClass([v class]);
        if ([name containsString:@"PlayerBar"] || [name containsString:@"Scrubber"] || [name containsString:@"EngagementPanel"] || [name containsString:@"Drawer"]) return YES;
    }
    return NO;
}

@implementation YTXSidePanGestureRecognizer
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    if (self.state != UIGestureRecognizerStatePossible) return;
    UIView *overlay = self.view;
    UITouch *touch = touches.anyObject;
    self.action = XSideOff;
    if (touches.count != 1 || [event touchesForGestureRecognizer:self].count > 1) { self.state = UIGestureRecognizerStateFailed; return; }
    if (!XPlayerLargeEnough(overlay) || XTouchOnSomethingElse(touch, overlay)) { self.state = UIGestureRecognizerStateFailed; return; }
    CGPoint p = [touch locationInView:overlay];
    CGFloat width = CGRectGetWidth(overlay.bounds), zone = width * XSideZoneFraction();
    if (p.x <= zone) self.action = XSideActionFor(YES);
    else if (p.x >= width - zone) self.action = XSideActionFor(NO);
#ifdef YTX_DEBUG
    YTMainAppVideoPlayerOverlayView *o = (YTMainAppVideoPlayerOverlayView *)overlay;
    GLog(@"touch x=%.0f/%.0f (%.2f) zone=%.0f action=%ld fullscreen=%d layout=%ld", p.x, width, p.x / width, zone, (long)self.action,
         [o respondsToSelector:@selector(isFullscreen)] ? o.isFullscreen : -1,
         [o respondsToSelector:@selector(playerViewLayout)] ? (long)o.playerViewLayout : -1L);
#endif
    if (self.action == XSideOff) self.state = UIGestureRecognizerStateFailed;
}
@end

@interface YTXSideGestureController : NSObject <UIGestureRecognizerDelegate>
+ (instancetype)shared;
- (void)handlePan:(YTXSidePanGestureRecognizer *)pan;
@end

@implementation YTXSideGestureController
+ (instancetype)shared {
    static YTXSideGestureController *shared; static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}

// Only a mostly vertical swipe becomes a side gesture; a sideways one goes back to YouTube (seek).
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
    if (![g isKindOfClass:[YTXSidePanGestureRecognizer class]]) return YES;
    CGPoint t = [(UIPanGestureRecognizer *)g translationInView:nil];
    BOOL vertical = fabs(t.y) > fabs(t.x) * 1.2;
    GLog(@"shouldBegin t=(%.0f,%.0f) -> %d", t.x, t.y, vertical);
    return vertical;
}

// YouTube's pans in and around the player wait until the side gesture has failed.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    if (other == g || ![g isKindOfClass:[YTXSidePanGestureRecognizer class]]) return NO;
    if (![other isKindOfClass:[UIPanGestureRecognizer class]] && ![NSStringFromClass([other class]) containsString:@"Pan"]) return NO;
    UIView *overlay = g.view, *view = other.view;
    if (!view) return NO;
    return [view isDescendantOfView:overlay.superview ?: overlay] || [overlay isDescendantOfView:view];
}

- (void)handlePan:(YTXSidePanGestureRecognizer *)pan {
    UIView *overlay = pan.view;
    YTXSideHud *hud = objc_getAssociatedObject(overlay, kXHud);
    if (!hud) {
        hud = [YTXSideHud new];
        objc_setAssociatedObject(overlay, kXHud, hud, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    switch (pan.state) {
        case UIGestureRecognizerStateBegan:
            pan.startValue = pan.lastValue = XCurrentValue(pan.action, overlay);
            GLog(@"began action=%ld start=%.2f", (long)pan.action, pan.startValue);
            [hud showAction:pan.action value:pan.startValue inView:overlay];
            break;
        case UIGestureRecognizerStateChanged: {
            CGFloat travel = MAX(CGRectGetHeight(overlay.bounds) * 0.75, 120);
            // Window coordinates: YouTube may move the player view while it is touched.
            CGFloat dy = [pan translationInView:nil].y;
            float value = (float)MAX(0.0, MIN(1.0, pan.startValue - dy / travel));
            if (fabsf(value - pan.lastValue) >= 0.005f) {
                XApplyValue(pan.action, overlay, value);
                pan.lastValue = value;
            }
            [hud showAction:pan.action value:value inView:overlay];
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed:
            // Set the last value once more: on the iPad brightness otherwise stops short of 0.
            XApplyValue(pan.action, overlay, pan.lastValue);
            GLog(@"end state=%ld value=%.2f", (long)pan.state, pan.lastValue);
            [hud hideSoon];
            break;
        default:
            break;
    }
}
@end

static BOOL XIsPan(UIGestureRecognizer *g) {
    return [g isKindOfClass:[UIPanGestureRecognizer class]] || [NSStringFromClass([g class]) containsString:@"Pan"];
}

// Every pan on the overlay and on the views above it waits for the side gesture to fail.
// Runs on each layout, because YouTube creates some of its recognizers later.
static void XSideRequireFailure(UIView *overlay, UIGestureRecognizer *side) {
    NSHashTable *linked = objc_getAssociatedObject(side, kXLinked);
    if (!linked) {
        linked = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(side, kXLinked, linked, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // Up to the window, not the window itself, and no private UIKit recognizers (window resizing etc.).
    for (UIView *v = overlay; v && ![v isKindOfClass:[UIWindow class]]; v = v.superview) {
        for (UIGestureRecognizer *g in v.gestureRecognizers) {
            if (g == side || !XIsPan(g) || [NSStringFromClass([g class]) hasPrefix:@"_"] || [linked containsObject:g]) continue;
            [g requireGestureRecognizerToFail:side];
            [linked addObject:g];
            GLog(@"%@ on %@ waits for the side gesture", NSStringFromClass([g class]), NSStringFromClass([v class]));
        }
    }
}

static void XSideAttach(UIView *overlay) {
    UIGestureRecognizer *existing = objc_getAssociatedObject(overlay, kXRecognizer);
    if (existing.view == overlay) { XSideRequireFailure(overlay, existing); return; }
    YTXSideGestureController *controller = [YTXSideGestureController shared];
    YTXSidePanGestureRecognizer *pan = [[YTXSidePanGestureRecognizer alloc] initWithTarget:controller action:@selector(handlePan:)];
    pan.maximumNumberOfTouches = 1;
    pan.delaysTouchesEnded = NO;
    pan.delegate = controller;
    [overlay addGestureRecognizer:pan];
    objc_setAssociatedObject(overlay, kXRecognizer, pan, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // The volume slider needs a moment after it is created, so create it now.
    if (XSideActionFor(YES) == XSideVolume || XSideActionFor(NO) == XSideVolume) XVolumeSlider(overlay);
    XSideRequireFailure(overlay, pan);
    GLog(@"attached to %@ %p", NSStringFromClass([overlay class]), overlay);
}

%hook YTMainAppVideoPlayerOverlayView
- (void)layoutSubviews {
    %orig;
    if (self.window) XSideAttach(self);
}
%end
