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

// BetterCCBrightness adds two legacy CCUIContinuousSliderView instances.
// ControlCenter27 paints an additional dark capsule/background behind these
// sliders. Disable only that background on those two sliders, leaving the
// regular system brightness slider untouched.
static BOOL IsBetterCCBExtraSlider(id self) {
    Class displayController = objc_getClass("CCUIDisplayBackgroundViewController");
    if (!displayController || ![self isKindOfClass:displayController]) return NO;
    Ivar whiteIvar = class_getInstanceVariable(displayController, "_whitePointSliderView");
    Ivar nightIvar = class_getInstanceVariable(displayController, "_nightShiftSliderView");
    id white = whiteIvar ? object_getIvar(self, whiteIvar) : nil;
    id night = nightIvar ? object_getIvar(self, nightIvar) : nil;
    return self == white || self == night;
}

static void (*OriginalSliderLayoutSubviews)(id self, SEL _cmd);
static void HookedSliderLayoutSubviews(id self, SEL _cmd) {
    if (OriginalSliderLayoutSubviews) OriginalSliderLayoutSubviews(self, _cmd);
    if (!IsBetterCCBExtraSlider(self)) return;
    SEL showBackground = sel_registerName("setBackgroundShown:");
    if ([self respondsToSelector:showBackground]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(self, showBackground, NO);
    }
    SEL setCornerRadius = sel_registerName("setContinuousCornerRadius:");
    if ([self respondsToSelector:setCornerRadius]) {
        ((void (*)(id, SEL, CGFloat))objc_msgSend)(self, setCornerRadius, [(UIView *)self bounds].size.width * 0.5);
    }
}

__attribute__((constructor)) static void TweakInitialize(void) {
    os_log(TweakLog(), "ApelinLoaded %{public}s in %{public}s", APELIN_BUILD_ID, getprogname());
    Class springBoard = objc_getClass("SpringBoard");
    if (springBoard) {
        MSHookMessageEx(springBoard, @selector(applicationDidFinishLaunching:),
                        (IMP)HookedDidFinishLaunching, (IMP *)&OriginalDidFinishLaunching);
    }
    Class sliderClass = objc_getClass("CCUIContinuousSliderView");
    if (sliderClass) {
        MSHookMessageEx(sliderClass, @selector(layoutSubviews),
                        (IMP)HookedSliderLayoutSubviews, (IMP *)&OriginalSliderLayoutSubviews);
    }
}
