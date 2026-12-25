// SPDX-License-Identifier: MIT
#import <UIKit/UIKit.h>
#import <os/log.h>
#import <substrate.h>
#import <objc/message.h>

static os_log_t TweakLog(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create(APELIN_PACKAGE_ID, "tweak"); });
    return log;
}

static void (*OriginalDidFinishLaunching)(id self, SEL _cmd, id application);
static void HookedDidFinishLaunching(id self, SEL _cmd, id application) {
    if (OriginalDidFinishLaunching) OriginalDidFinishLaunching(self, _cmd, application);
    os_log(TweakLog(), "ApelinHooked %{public}s -[SpringBoard applicationDidFinishLaunching:]", APELIN_BUILD_ID);
}

static __weak UIView *GrapeWhitePointSlider;
static __weak UIView *GrapeNightShiftSlider;
static BOOL GrapeDisplayHooksInstalled;
static BOOL GrapeSliderHookInstalled;
static BOOL GrapeDisplayLayoutHookInstalled;

static void (*OriginalSetWhitePointSliderView)(id self, SEL _cmd, UIView *view);
static void HookedSetWhitePointSliderView(id self, SEL _cmd, UIView *view) {
    if (OriginalSetWhitePointSliderView) OriginalSetWhitePointSliderView(self, _cmd, view);
    GrapeWhitePointSlider = view;
    os_log(TweakLog(), "WhitePoint setter hit class=%{public}s", view ? object_getClassName(view) : "nil");
}

static void (*OriginalSetNightShiftSliderView)(id self, SEL _cmd, UIView *view);
static void HookedSetNightShiftSliderView(id self, SEL _cmd, UIView *view) {
    if (OriginalSetNightShiftSliderView) OriginalSetNightShiftSliderView(self, _cmd, view);
    GrapeNightShiftSlider = view;
    os_log(TweakLog(), "NightShift setter hit class=%{public}s", view ? object_getClassName(view) : "nil");
}

static BOOL IsBetterCCBExtraSlider(id self) {
    return self == GrapeWhitePointSlider || self == GrapeNightShiftSlider;
}

static void ApplyExtraSliderAppearance(id slider) {
    if (!slider || !IsBetterCCBExtraSlider(slider)) return;
    UIView *sliderView = (UIView *)slider;

    // C27 supplies the outer dark "ears" through this background. Keep the
    // slider itself, but remove only that extra platter and restore a capsule
    // clip on every layout pass (C27 can recreate the background).
    SEL showBackground = sel_registerName("setBackgroundShown:");
    if ([slider respondsToSelector:showBackground]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(slider, showBackground, NO);
    }
    SEL radiusSelector = sel_registerName("setContinuousSliderCornerRadius:");
    if ([slider respondsToSelector:radiusSelector]) {
        CGFloat radius = sliderView.bounds.size.height * 0.5;
        ((void (*)(id, SEL, CGFloat))objc_msgSend)(slider, radiusSelector, radius);
    }
    sliderView.layer.cornerRadius = sliderView.bounds.size.height * 0.5;
    sliderView.layer.masksToBounds = YES;

    UIView *background = nil;
    SEL backgroundSelector = sel_registerName("backgroundView");
    if ([slider respondsToSelector:backgroundSelector]) {
        background = ((id (*)(id, SEL))objc_msgSend)(slider, backgroundSelector);
    }
    if (background && background != slider) {
        background.hidden = YES;
        background.alpha = 0.0;
    }
}

static void (*OriginalSliderLayoutSubviews)(id self, SEL _cmd);
static void HookedSliderLayoutSubviews(id self, SEL _cmd) {
    if (OriginalSliderLayoutSubviews) OriginalSliderLayoutSubviews(self, _cmd);
    if (!IsBetterCCBExtraSlider(self)) return;
    os_log(TweakLog(), "Extra slider layout hit class=%{public}s", object_getClassName(self));
    ApplyExtraSliderAppearance(self);
}

static void (*OriginalDisplayLayoutSubviews)(id self, SEL _cmd);
static void HookedDisplayLayoutSubviews(id self, SEL _cmd) {
    if (OriginalDisplayLayoutSubviews) OriginalDisplayLayoutSubviews(self, _cmd);
    ApplyExtraSliderAppearance(GrapeWhitePointSlider);
    ApplyExtraSliderAppearance(GrapeNightShiftSlider);
}

static void InstallDisplayHooksIfAvailable(void) {
    Class displayController = objc_getClass("CCUIDisplayBackgroundViewController");
    Class sliderClass = objc_getClass("CCUIContinuousSliderView");
    os_log(TweakLog(), "CC hook probe displayController=%{public}s sliderClass=%{public}s",
          displayController ? "found" : "missing", sliderClass ? "found" : "missing");
    if (displayController && !GrapeDisplayHooksInstalled) {
        MSHookMessageEx(displayController, sel_registerName("setWhitePointSliderView:"),
                        (IMP)HookedSetWhitePointSliderView, (IMP *)&OriginalSetWhitePointSliderView);
        MSHookMessageEx(displayController, sel_registerName("setNightShiftSliderView:"),
                        (IMP)HookedSetNightShiftSliderView, (IMP *)&OriginalSetNightShiftSliderView);
        GrapeDisplayHooksInstalled = YES;
        os_log(TweakLog(), "CC display hooks installed");
    }
    if (displayController && !GrapeDisplayLayoutHookInstalled) {
        MSHookMessageEx(displayController, @selector(layoutSubviews),
                        (IMP)HookedDisplayLayoutSubviews, (IMP *)&OriginalDisplayLayoutSubviews);
        GrapeDisplayLayoutHookInstalled = YES;
        os_log(TweakLog(), "CC display layout hook installed");
    }
    if (sliderClass && !GrapeSliderHookInstalled) {
        MSHookMessageEx(sliderClass, @selector(layoutSubviews),
                        (IMP)HookedSliderLayoutSubviews, (IMP *)&OriginalSliderLayoutSubviews);
        GrapeSliderHookInstalled = YES;
        os_log(TweakLog(), "CC slider hook installed");
    }
}

static void ScheduleControlCenterHookRetries(void) {
    NSArray<NSNumber *> *delays = @[@0.5, @2.0, @5.0, @10.0];
    for (NSNumber *delay in delays) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ InstallDisplayHooksIfAvailable(); });
    }
}

__attribute__((constructor)) static void TweakInitialize(void) {
    os_log(TweakLog(), "ApelinLoaded %{public}s in %{public}s", APELIN_BUILD_ID, getprogname());
    Class springBoard = objc_getClass("SpringBoard");
    if (springBoard) {
        MSHookMessageEx(springBoard, @selector(applicationDidFinishLaunching:),
                        (IMP)HookedDidFinishLaunching, (IMP *)&OriginalDidFinishLaunching);
    }
    InstallDisplayHooksIfAvailable();
    ScheduleControlCenterHookRetries();
}
