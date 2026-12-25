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

// BetterCCBrightness adds two legacy sliders to the display controller. Keep
// the actual instances captured by the controller setters; looking up ivars
// from the slider object itself cannot work because the slider is not its
// controller.
static __weak UIView *GrapeWhitePointSlider;
static __weak UIView *GrapeNightShiftSlider;

static void (*OriginalSetWhitePointSliderView)(id self, SEL _cmd, UIView *view);
static void HookedSetWhitePointSliderView(id self, SEL _cmd, UIView *view) {
    if (OriginalSetWhitePointSliderView) OriginalSetWhitePointSliderView(self, _cmd, view);
    GrapeWhitePointSlider = view;
}

static void (*OriginalSetNightShiftSliderView)(id self, SEL _cmd, UIView *view);
static void HookedSetNightShiftSliderView(id self, SEL _cmd, UIView *view) {
    if (OriginalSetNightShiftSliderView) OriginalSetNightShiftSliderView(self, _cmd, view);
    GrapeNightShiftSlider = view;
}

static BOOL IsBetterCCBExtraSlider(id self) {
    return self == GrapeWhitePointSlider || self == GrapeNightShiftSlider;
}

static void (*OriginalSliderLayoutSubviews)(id self, SEL _cmd);
static void HookedSliderLayoutSubviews(id self, SEL _cmd) {
    if (OriginalSliderLayoutSubviews) OriginalSliderLayoutSubviews(self, _cmd);
    if (!IsBetterCCBExtraSlider(self)) return;
    SEL showBackground = sel_registerName("setBackgroundShown:");
    if ([self respondsToSelector:showBackground]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(self, showBackground, NO);
    }
    UIView *background = nil;
    SEL backgroundSelector = sel_registerName("backgroundView");
    if ([self respondsToSelector:backgroundSelector]) {
        background = ((id (*)(id, SEL))objc_msgSend)(self, backgroundSelector);
    }
    if (background && background != self) {
        background.hidden = YES;
        background.alpha = 0.0;
    }
}

__attribute__((constructor)) static void TweakInitialize(void) {
    os_log(TweakLog(), "ApelinLoaded %{public}s in %{public}s", APELIN_BUILD_ID, getprogname());
    Class springBoard = objc_getClass("SpringBoard");
    if (springBoard) {
        MSHookMessageEx(springBoard, @selector(applicationDidFinishLaunching:),
                        (IMP)HookedDidFinishLaunching, (IMP *)&OriginalDidFinishLaunching);
    }
    Class displayController = objc_getClass("CCUIDisplayBackgroundViewController");
    if (displayController) {
        MSHookMessageEx(displayController, sel_registerName("setWhitePointSliderView:"),
                        (IMP)HookedSetWhitePointSliderView, (IMP *)&OriginalSetWhitePointSliderView);
        MSHookMessageEx(displayController, sel_registerName("setNightShiftSliderView:"),
                        (IMP)HookedSetNightShiftSliderView, (IMP *)&OriginalSetNightShiftSliderView);
    }
    Class sliderClass = objc_getClass("CCUIContinuousSliderView");
    if (sliderClass) {
        MSHookMessageEx(sliderClass, @selector(layoutSubviews),
                        (IMP)HookedSliderLayoutSubviews, (IMP *)&OriginalSliderLayoutSubviews);
    }
}
