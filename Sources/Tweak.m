// SPDX-License-Identifier: MIT
#import <UIKit/UIKit.h>
#import <os/log.h>
#import <substrate.h>
#import <objc/message.h>
#import <objc/runtime.h>

static os_log_t TweakLog(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create(APELIN_PACKAGE_ID, "tweak"); });
    return log;
}

static __weak UIView *GrapeWhitePointSlider;
static __weak UIView *GrapeNightShiftSlider;
static __weak UIView *GrapeWhitePointMaterial;
static __weak UIView *GrapeNightShiftMaterial;
static BOOL GrapeApplying;
static NSTimeInterval GrapeControlCenterPassThroughGuardUntil;

static UIView *GrapeGetView(id object, const char *name) {
    SEL selector = sel_registerName(name);
    if (![object respondsToSelector:selector]) return nil;
    id value = ((id (*)(id, SEL))objc_msgSend)(object, selector);
    return [value isKindOfClass:UIView.class] ? value : nil;
}

static BOOL GrapeIsExtraSlider(id view) {
    return view && (view == GrapeWhitePointSlider || view == GrapeNightShiftSlider);
}

static BOOL GrapeIsInsideExtraSlider(UIView *view) {
    for (UIView *parent = view; parent; parent = parent.superview) {
        if (GrapeIsExtraSlider(parent)) return YES;
    }
    return NO;
}

static void GrapeClipCapsule(UIView *view) {
    if (!view) return;
    CGFloat edge = MIN(view.bounds.size.width, view.bounds.size.height);
    if (edge <= 0 || !isfinite(edge)) return;
    view.layer.cornerRadius = edge * 0.5;
    view.layer.cornerCurve = @"continuous";
    view.clipsToBounds = YES;
}

static void GrapeHideBackgroundTree(UIView *view) {
    // Restrict traversal to the extra slider: never hide its material siblings,
    // which may carry the slider's own visible track or content.
    for (UIView *child in view.subviews) {
        NSString *name = NSStringFromClass(child.class);
        if ([name isEqualToString:@"C27BackgroundHolder"] ||
            [name isEqualToString:@"C27SliderResizeBlur"]) {
            child.hidden = YES;
            child.alpha = 0;
        } else {
            GrapeHideBackgroundTree(child);
        }
    }
}

static void GrapeApplySlider(UIView *slider, UIView *material) {
    if (!slider) return;
    SEL backgroundShown = sel_registerName("setBackgroundShown:");
    if ([slider respondsToSelector:backgroundShown]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(slider, backgroundShown, NO);
    }
    CGFloat radius = MIN(slider.bounds.size.width, slider.bounds.size.height) * 0.5;
    SEL cornerRadius = sel_registerName("setContinuousSliderCornerRadius:");
    if (radius > 0 && [slider respondsToSelector:cornerRadius]) {
        ((void (*)(id, SEL, CGFloat))objc_msgSend)(slider, cornerRadius, radius);
    }
    GrapeClipCapsule(slider);
    // BetterCCBrightness owns a separate material container for each extra
    // slider. Clip it as well: a sibling/outer C27 backdrop escapes slider clips.
    GrapeClipCapsule(material);
    UIView *background = GrapeGetView(slider, "backgroundView");
    if (background && background != slider) {
        background.hidden = YES;
        background.alpha = 0;
    }
    GrapeHideBackgroundTree(slider);
}

static void GrapeApplyAll(void) {
    if (GrapeApplying) return;
    GrapeApplying = YES;
    GrapeApplySlider(GrapeWhitePointSlider, GrapeWhitePointMaterial);
    GrapeApplySlider(GrapeNightShiftSlider, GrapeNightShiftMaterial);
    GrapeApplying = NO;
}

static void GrapeRefreshController(id controller) {
    UIView *white = GrapeGetView(controller, "whitePointSliderView");
    UIView *night = GrapeGetView(controller, "nightShiftSliderView");
    if (white) GrapeWhitePointSlider = white;
    if (night) GrapeNightShiftSlider = night;
    GrapeWhitePointMaterial = GrapeGetView(controller, "whitePointMaterialView");
    GrapeNightShiftMaterial = GrapeGetView(controller, "nightShiftMaterialView");
    GrapeApplyAll();
}

static void (*GrapeOriginalWhiteSetter)(id, SEL, UIView *);
static void GrapeWhiteSetter(id self, SEL cmd, UIView *view) {
    GrapeOriginalWhiteSetter(self, cmd, view);
    GrapeWhitePointSlider = view;
    GrapeRefreshController(self);
}
static void (*GrapeOriginalNightSetter)(id, SEL, UIView *);
static void GrapeNightSetter(id self, SEL cmd, UIView *view) {
    GrapeOriginalNightSetter(self, cmd, view);
    GrapeNightShiftSlider = view;
    GrapeRefreshController(self);
}
static void (*GrapeOriginalViewDidLoad)(id, SEL);
static void GrapeViewDidLoad(id self, SEL cmd) {
    GrapeOriginalViewDidLoad(self, cmd);
    GrapeRefreshController(self);
}
static void (*GrapeOriginalViewDidLayout)(id, SEL);
static void GrapeViewDidLayout(id self, SEL cmd) {
    GrapeOriginalViewDidLayout(self, cmd);
    GrapeRefreshController(self);
}
static void (*GrapeOriginalViewDidAppear)(id, SEL, BOOL);
static void GrapeViewDidAppear(id self, SEL cmd, BOOL animated) {
    GrapeOriginalViewDidAppear(self, cmd, animated);
    GrapeRefreshController(self);
}
static void (*GrapeOriginalSliderLayout)(id, SEL);
static void GrapeSliderLayout(id self, SEL cmd) {
    GrapeOriginalSliderLayout(self, cmd);
    if (GrapeIsExtraSlider(self)) GrapeApplyAll();
}

static void GrapeHideC27Background(UIView *view) {
    if (!GrapeIsInsideExtraSlider(view)) return;
    view.hidden = YES;
    view.alpha = 0;
}

static BOOL GrapeControlCenterPassThroughGuardActive(void) {
    return NSProcessInfo.processInfo.systemUptime < GrapeControlCenterPassThroughGuardUntil;
}

static BOOL GrapeIsC27PassThroughView(UIView *view) {
    return view && [NSStringFromClass(view.class) isEqualToString:@"C27PassThroughView"];
}

static void GrapeEnablePassThroughChain(UIView *view) {
    if (!GrapeControlCenterPassThroughGuardActive() || !view) return;
    if (GrapeIsC27PassThroughView(view)) {
        // UIKit returns nil before pointInside:/hitTest: when interaction is disabled.
        // ControlCenter uses this view as its temporary event boundary.
        view.userInteractionEnabled = YES;
        for (UIView *parent = view.superview; parent; parent = parent.superview) {
            if (!parent.hidden && parent.alpha > 0.0) parent.userInteractionEnabled = YES;
        }
        return;
    }
    for (UIView *child in view.subviews) GrapeEnablePassThroughChain(child);
}

static void GrapeLogControlCenterWindows(void);

static void (*GrapeOriginalOverlayViewDidAppear)(id, SEL, BOOL);
static void GrapeOverlayViewDidAppear(id self, SEL cmd, BOOL animated) {
    GrapeOriginalOverlayViewDidAppear(self, cmd, animated);
    GrapeControlCenterPassThroughGuardUntil = NSProcessInfo.processInfo.systemUptime + 1.0;
    GrapeEnablePassThroughChain(((UIViewController *)self).view);
}

static void (*GrapeOriginalOverlayViewWillAppear)(id, SEL, BOOL);
static void GrapeOverlayViewWillAppear(id self, SEL cmd, BOOL animated) {
    // Keep taps made just as Control Center arrives inside its own window.
    GrapeControlCenterPassThroughGuardUntil = NSProcessInfo.processInfo.systemUptime + 1.0;
    GrapeOriginalOverlayViewWillAppear(self, cmd, animated);
    GrapeEnablePassThroughChain(((UIViewController *)self).view);
    GrapeLogControlCenterWindows();
}

static void GrapeLogControlCenterWindows(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            os_log(TweakLog(), "CC window level=%.1f hidden=%{public}s class=%{public}s",
                   window.windowLevel, window.hidden ? "yes" : "no",
                   NSStringFromClass(window.class).UTF8String);
        }
    }
}

static BOOL GrapeViewTreeContainsPassThrough(UIView *view) {
    if ([NSStringFromClass(view.class) isEqualToString:@"C27PassThroughView"]) return YES;
    for (UIView *child in view.subviews) {
        if (GrapeViewTreeContainsPassThrough(child)) return YES;
    }
    return NO;
}

static BOOL GrapeIsControlCenterWindow(UIWindow *window) {
    if (!window) return NO;
    NSString *name = NSStringFromClass(window.class).lowercaseString;
    if ([name containsString:@"controlcenter"] || [name containsString:@"ccui"]) return YES;
    return GrapeViewTreeContainsPassThrough(window);
}

static void (*GrapeOriginalControlCenterWindowSetHidden)(id, SEL, BOOL);
static void GrapeControlCenterWindowSetHidden(id self, SEL cmd, BOOL hidden) {
    if (!hidden) {
        GrapeControlCenterPassThroughGuardUntil = NSProcessInfo.processInfo.systemUptime + 1.0;
    }
    GrapeOriginalControlCenterWindowSetHidden(self, cmd, hidden);
    if (!hidden) ((UIView *)self).userInteractionEnabled = YES;
}

static BOOL GrapeShouldProtectWindow(UIView *window, CGPoint point) {
    CGRect bounds = window.bounds;
    BOOL inBounds = point.x >= bounds.origin.x && point.y >= bounds.origin.y &&
        point.x < bounds.origin.x + bounds.size.width &&
        point.y < bounds.origin.y + bounds.size.height;
    return GrapeControlCenterPassThroughGuardActive() && !window.hidden &&
        window.alpha > 0.01 && inBounds;
}

static void (*GrapeOriginalControlCenterWindowSetInteraction)(id, SEL, BOOL);
static void GrapeControlCenterWindowSetInteraction(id self, SEL cmd, BOOL enabled) {
    if (!enabled && !((UIView *)self).hidden && GrapeControlCenterPassThroughGuardActive()) {
        enabled = YES;
    }
    GrapeOriginalControlCenterWindowSetInteraction(self, cmd, enabled);
}

static BOOL (*GrapeOriginalControlCenterWindowPointInside)(id, SEL, CGPoint, UIEvent *);
static BOOL GrapeControlCenterWindowPointInside(id self, SEL cmd, CGPoint point, UIEvent *event) {
    return GrapeOriginalControlCenterWindowPointInside(self, cmd, point, event) ||
        GrapeShouldProtectWindow(self, point);
}

static UIView *(*GrapeOriginalControlCenterWindowHitTest)(id, SEL, CGPoint, UIEvent *);
static UIView *GrapeControlCenterWindowHitTest(id self, SEL cmd, CGPoint point, UIEvent *event) {
    UIView *hit = GrapeOriginalControlCenterWindowHitTest(self, cmd, point, event);
    if (!hit && GrapeShouldProtectWindow(self, point)) {
        os_log(TweakLog(), "SBControlCenterWindow fallback hit");
        return (UIView *)self;
    }
    return hit;
}

static UIView *(*GrapeOriginalWindowHitTest)(id, SEL, CGPoint, UIEvent *);
static UIView *GrapeWindowHitTest(id self, SEL cmd, CGPoint point, UIEvent *event) {
    UIView *hit = GrapeOriginalWindowHitTest(self, cmd, point, event);
    if (!hit && GrapeShouldProtectWindow(self, point) &&
        GrapeIsControlCenterWindow((UIWindow *)self)) {
        os_log(TweakLog(), "CC window fallback hit %{public}s", NSStringFromClass([self class]).UTF8String);
        return (UIView *)self;
    }
    return hit;
}

static void (*GrapeOriginalPassThroughSetUserInteractionEnabled)(id, SEL, BOOL);
static void GrapePassThroughSetUserInteractionEnabled(id self, SEL cmd, BOOL enabled) {
    if (!enabled && GrapeControlCenterPassThroughGuardActive()) enabled = YES;
    GrapeOriginalPassThroughSetUserInteractionEnabled(self, cmd, enabled);
}

static BOOL (*GrapeOriginalPassThroughPointInside)(id, SEL, CGPoint, UIEvent *);
static BOOL GrapePassThroughPointInside(id self, SEL cmd, CGPoint point, UIEvent *event) {
    BOOL inside = GrapeOriginalPassThroughPointInside(self, cmd, point, event);
    CGRect bounds = ((UIView *)self).bounds;
    BOOL inBounds = point.x >= bounds.origin.x && point.x <= bounds.origin.x + bounds.size.width &&
                    point.y >= bounds.origin.y && point.y <= bounds.origin.y + bounds.size.height;
    return inside || (GrapeControlCenterPassThroughGuardActive() && inBounds);
}

static UIView *(*GrapeOriginalPassThroughHitTest)(id, SEL, CGPoint, UIEvent *);
static UIView *GrapePassThroughHitTest(id self, SEL cmd, CGPoint point, UIEvent *event) {
    UIView *hit = GrapeOriginalPassThroughHitTest(self, cmd, point, event);
    if (hit) return hit;
    CGRect bounds = ((UIView *)self).bounds;
    BOOL inBounds = point.x >= bounds.origin.x && point.x <= bounds.origin.x + bounds.size.width &&
                    point.y >= bounds.origin.y && point.y <= bounds.origin.y + bounds.size.height;
    if (GrapeControlCenterPassThroughGuardActive() && inBounds) return (UIView *)self;
    return nil;
}

static void (*GrapeOriginalHolderLayout)(id, SEL);
static void GrapeHolderLayout(id self, SEL cmd) {
    GrapeOriginalHolderLayout(self, cmd);
    GrapeHideC27Background(self);
}
static void (*GrapeOriginalBlurLayout)(id, SEL);
static void GrapeBlurLayout(id self, SEL cmd) {
    GrapeOriginalBlurLayout(self, cmd);
    GrapeHideC27Background(self);
}

static void GrapeInstallOne(const char *className, SEL selector, IMP replacement, IMP *original) {
    if (*original) return;
    Class cls = objc_getClass(className);
    // BetterCCBrightness adds selectors at runtime; seeing the class alone is
    // insufficient. Retry until that particular method actually exists.
    if (!cls || !class_getInstanceMethod(cls, selector)) return;
    MSHookMessageEx(cls, selector, replacement, original);
    os_log(TweakLog(), "Grape installed %{public}s %{public}s build=%{public}s",
           className, sel_getName(selector), APELIN_BUILD_ID);
}

static void GrapeInstallHooks(void) {
    const char *controller = "CCUIDisplayBackgroundViewController";
    GrapeInstallOne(controller, sel_registerName("setWhitePointSliderView:"),
                    (IMP)GrapeWhiteSetter, (IMP *)&GrapeOriginalWhiteSetter);
    GrapeInstallOne(controller, sel_registerName("setNightShiftSliderView:"),
                    (IMP)GrapeNightSetter, (IMP *)&GrapeOriginalNightSetter);
    GrapeInstallOne(controller, @selector(viewDidLoad),
                    (IMP)GrapeViewDidLoad, (IMP *)&GrapeOriginalViewDidLoad);
    GrapeInstallOne(controller, @selector(viewDidLayoutSubviews),
                    (IMP)GrapeViewDidLayout, (IMP *)&GrapeOriginalViewDidLayout);
    GrapeInstallOne(controller, @selector(viewDidAppear:),
                    (IMP)GrapeViewDidAppear, (IMP *)&GrapeOriginalViewDidAppear);
    GrapeInstallOne("CCUIContinuousSliderView", @selector(layoutSubviews),
                    (IMP)GrapeSliderLayout, (IMP *)&GrapeOriginalSliderLayout);
    GrapeInstallOne("C27BackgroundHolder", @selector(layoutSubviews),
                    (IMP)GrapeHolderLayout, (IMP *)&GrapeOriginalHolderLayout);
    GrapeInstallOne("C27SliderResizeBlur", @selector(layoutSubviews),
                    (IMP)GrapeBlurLayout, (IMP *)&GrapeOriginalBlurLayout);
    GrapeInstallOne("CCUIModularControlCenterOverlayViewController", @selector(viewWillAppear:),
                    (IMP)GrapeOverlayViewWillAppear, (IMP *)&GrapeOriginalOverlayViewWillAppear);
    GrapeInstallOne("CCUIModularControlCenterOverlayViewController", @selector(viewDidAppear:),
                    (IMP)GrapeOverlayViewDidAppear, (IMP *)&GrapeOriginalOverlayViewDidAppear);
    GrapeInstallOne("SBControlCenterWindow", @selector(setUserInteractionEnabled:),
                    (IMP)GrapeControlCenterWindowSetInteraction,
                    (IMP *)&GrapeOriginalControlCenterWindowSetInteraction);
    GrapeInstallOne("SBControlCenterWindow", @selector(pointInside:withEvent:),
                    (IMP)GrapeControlCenterWindowPointInside,
                    (IMP *)&GrapeOriginalControlCenterWindowPointInside);
    GrapeInstallOne("SBControlCenterWindow", @selector(setHidden:),
                    (IMP)GrapeControlCenterWindowSetHidden,
                    (IMP *)&GrapeOriginalControlCenterWindowSetHidden);
    GrapeInstallOne("SBControlCenterWindow", @selector(hitTest:withEvent:),
                    (IMP)GrapeControlCenterWindowHitTest,
                    (IMP *)&GrapeOriginalControlCenterWindowHitTest);
    GrapeInstallOne("UIWindow", @selector(hitTest:withEvent:),
                    (IMP)GrapeWindowHitTest, (IMP *)&GrapeOriginalWindowHitTest);
    GrapeInstallOne("C27PassThroughView", @selector(setUserInteractionEnabled:),
                    (IMP)GrapePassThroughSetUserInteractionEnabled,
                    (IMP *)&GrapeOriginalPassThroughSetUserInteractionEnabled);
    GrapeInstallOne("C27PassThroughView", @selector(pointInside:withEvent:),
                    (IMP)GrapePassThroughPointInside, (IMP *)&GrapeOriginalPassThroughPointInside);
    GrapeInstallOne("C27PassThroughView", @selector(hitTest:withEvent:),
                    (IMP)GrapePassThroughHitTest, (IMP *)&GrapeOriginalPassThroughHitTest);
}

static void GrapeScheduleRetry(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        GrapeInstallHooks();
        // Modules may load long after SpringBoard starts. Stop only when every
        // expected selector is hooked, rather than after a fixed ten seconds.
        if (!GrapeOriginalWhiteSetter || !GrapeOriginalNightSetter ||
            !GrapeOriginalViewDidLoad || !GrapeOriginalViewDidLayout ||
            !GrapeOriginalViewDidAppear || !GrapeOriginalSliderLayout ||
            !GrapeOriginalHolderLayout || !GrapeOriginalBlurLayout ||
            !GrapeOriginalOverlayViewWillAppear || !GrapeOriginalOverlayViewDidAppear ||
            !GrapeOriginalControlCenterWindowSetInteraction ||
            !GrapeOriginalControlCenterWindowPointInside || !GrapeOriginalControlCenterWindowSetHidden ||
            !GrapeOriginalControlCenterWindowHitTest || !GrapeOriginalWindowHitTest ||
            !GrapeOriginalPassThroughSetUserInteractionEnabled ||
            !GrapeOriginalPassThroughPointInside ||
            !GrapeOriginalPassThroughHitTest) GrapeScheduleRetry();
    });
}

__attribute__((constructor)) static void TweakInitialize(void) {
    os_log(TweakLog(), "ApelinLoaded %{public}s in %{public}s", APELIN_BUILD_ID, getprogname());
    dispatch_async(dispatch_get_main_queue(), ^{
        GrapeInstallHooks();
        GrapeScheduleRetry();
    });
}
