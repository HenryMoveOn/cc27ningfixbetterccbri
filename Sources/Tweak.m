// SPDX-License-Identifier: MIT
#import <UIKit/UIKit.h>
#import <os/log.h>
#import <substrate.h>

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

// BetterCCBrightness uses these views as the independent white-point and
// Night Shift slider material containers. On the iOS 27 CC implementation the
// inherited capsule background exposes four dark corner lobes; make the
// material view itself clip its own rounded surface instead.
static void (*OriginalSetWhitePointMaterialView)(id self, SEL _cmd, UIView *view);
static void HookedSetWhitePointMaterialView(id self, SEL _cmd, UIView *view) {
    if (view) {
        view.clipsToBounds = YES;
        view.layer.masksToBounds = YES;
    }
    if (OriginalSetWhitePointMaterialView) OriginalSetWhitePointMaterialView(self, _cmd, view);
    if (view) {
        view.clipsToBounds = YES;
        view.layer.masksToBounds = YES;
    }
}

static void (*OriginalSetNightShiftMaterialView)(id self, SEL _cmd, UIView *view);
static void HookedSetNightShiftMaterialView(id self, SEL _cmd, UIView *view) {
    if (view) {
        view.clipsToBounds = YES;
        view.layer.masksToBounds = YES;
    }
    if (OriginalSetNightShiftMaterialView) OriginalSetNightShiftMaterialView(self, _cmd, view);
    if (view) {
        view.clipsToBounds = YES;
        view.layer.masksToBounds = YES;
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
        MSHookMessageEx(displayController, @selector(setWhitePointMaterialView:),
                        (IMP)HookedSetWhitePointMaterialView, (IMP *)&OriginalSetWhitePointMaterialView);
        MSHookMessageEx(displayController, @selector(setNightShiftMaterialView:),
                        (IMP)HookedSetNightShiftMaterialView, (IMP *)&OriginalSetNightShiftMaterialView);
    }
}
