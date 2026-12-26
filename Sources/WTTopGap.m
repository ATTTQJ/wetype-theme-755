#import "WTTopGap.h"
#import "WTTopGapPolicy.h"
#import "WTTheme.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <dlfcn.h>
#import <string.h>
#import <stdatomic.h>

// Only verified in wxkb_plugin from 4.0.4 (759). Check the code identity too:
// signing may change the bundle identifier but not the original executable UUID.
static BOOL WTTopGapVerifiedImage(const struct mach_header *header) {
    if (!header || header->magic != MH_MAGIC_64 || header->filetype != MH_EXECUTE) return NO;
    const struct mach_header_64 *h = (const struct mach_header_64 *)header;
    const uint8_t *cmd = (const uint8_t *)(h + 1);
    size_t left = h->sizeofcmds;
    const uint8_t uuid[16] = {0x15,0x0b,0xce,0x5f,0xb4,0x4c,0x3b,0xa2,0xa1,0x9a,0xc1,0x38,0xb9,0x84,0x76,0x2f};
    for (uint32_t i=0; i<h->ncmds && left >= sizeof(struct load_command); i++) {
        const struct load_command *lc = (const struct load_command *)cmd;
        if (lc->cmdsize < sizeof(*lc) || lc->cmdsize > left) return NO;
        if (lc->cmd == LC_UUID)
            return lc->cmdsize >= sizeof(struct uuid_command) &&
                   !memcmp(((const struct uuid_command *)cmd)->uuid, uuid, sizeof(uuid));
        cmd += lc->cmdsize; left -= lc->cmdsize;
    }
    return NO;
}

static Class WTGapContext;
static BOOL WTGapInstalled;
// Encoded atomically: -1 follows native, 0..17 is the legacy limit,
// 100..148 is the requested extension padding. No settings I/O during layout.
static _Atomic(double) WTGapMode = -1;
static Method WTGapFrameMethod, WTGapUpdateMethod, WTGapGetterMethod;
static ptrdiff_t WTGapAdjustOffset;
static CGRect (*WTGapOriginalFrame)(id,SEL,CGRect);
static __weak UIViewController *WTGapRefreshController;
static BOOL WTGapRefreshQueued;
static Method WTGapRequestMethod;
static SEL WTGapBandSel, WTGapBoundsSel, WTGapBiasSel, WTGapOverrideSel, WTGapAccessorySel, WTGapDebugSel;
static CGFloat (*WTGapOriginal)(id,SEL), (*WTGapBounds)(id,SEL), (*WTGapAccessory)(id,SEL), (*WTGapDebug)(id,SEL);
static id (*WTGapOverride)(id,SEL);
static BOOL (*WTGapBand)(id,SEL), (*WTGapBias)(id,SEL);

static Method WTGapOwned(Class cls, SEL sel, const char *abi, const struct mach_header *image) {
    Method m = class_getInstanceMethod(cls,sel);
    if (!m || strcmp(method_getTypeEncoding(m),abi)) return NULL;
    Dl_info info;
    return dladdr((const void *)method_getImplementation(m), &info) && info.dli_fbase == (const void *)image ? m : NULL;
}

static BOOL WTGapEligible(id context) {
    if (!NSThread.isMainThread || object_getClass(context) != WTGapContext) return NO;
    // Verified 759 BOOL: native interactive resize treats requested height as a
    // content-frame height, not an inputView constraint. Leave it completely alone.
    uint8_t adjusting = 0;
    memcpy(&adjusting,(const uint8_t *)(__bridge const void *)context + WTGapAdjustOffset,1);
    return !adjusting && !WTGapBias(context,WTGapBiasSel) && !WTGapOverride(context,WTGapOverrideSel) &&
           WTGapAccessory(context,WTGapAccessorySel)==0 && WTGapDebug(context,WTGapDebugSel)==0;
}

static CGFloat WTGapRequested(id context, SEL selector) {
    CGFloat native = WTGapOriginal(context,selector);
    double mode=atomic_load_explicit(&WTGapMode,memory_order_relaxed);
    if (mode < 0 || !WTGapEligible(context)) return native;
    if (mode >= 100) return WTTopGapTargetHeight(native,WTGapBounds(context,WTGapBoundsSel),mode-100);
    if (mode >= 17 || !WTGapBand(context,WTGapBandSel)) return native;
    return WTTopGapCappedHeight(native,WTGapBounds(context,WTGapBoundsSel),mode);
}

static CGRect WTGapContentFrame(id context, SEL selector, CGRect bounds) {
    double mode=atomic_load_explicit(&WTGapMode,memory_order_relaxed);
    if (mode>100 && WTGapEligible(context) && isfinite(bounds.origin.x) && isfinite(bounds.origin.y) &&
        bounds.size.width>0 && bounds.size.width<=2048) {
        CGFloat content=WTGapBounds(context,WTGapBoundsSel);
        CGFloat native=WTGapOriginal(context,method_getName(WTGapRequestMethod));
        if (WTTopGapTargetOK(native,content,mode-100)) {
            CGFloat granted=WTTopGapGranted(bounds.size.height,content,mode-100);
            // Pass the remainder to the ORIGINAL layout function, preserving all
            // native compensation/anchoring and local keyboard touch coordinates.
            bounds.origin.y+=granted; bounds.size.height-=granted;
        }
    }
    return WTGapOriginalFrame(context,selector,bounds);
}

void WTInstallTopGap(void) {
    NSBundle *bundle = NSBundle.mainBundle;
    if (UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone ||
        ![bundle.infoDictionary[@"NSExtension"][@"NSExtensionPointIdentifier"] isEqual:@"com.apple.keyboard-service"] ||
        ![bundle.infoDictionary[@"CFBundleVersion"] isEqual:@"759"] ||
        ![bundle.infoDictionary[@"CFBundleShortVersionString"] isEqual:@"4.0.4"]) return;
    const struct mach_header *image = _dyld_get_image_header(0);
    if (!WTTopGapVerifiedImage(image)) return;
    Class ctx = NSClassFromString(@"WBInputViewContext");
    if (!ctx) return;
    SEL request = NSSelectorFromString(@"requestedInputViewHeight");
    WTGapBandSel = NSSelectorFromString(@"usesKeyboardTopBand");
    WTGapBoundsSel = NSSelectorFromString(@"boundingHeight");
    WTGapBiasSel = NSSelectorFromString(@"handBiasEnabled");
    WTGapOverrideSel = NSSelectorFromString(@"overrideHeightBlock");
    WTGapAccessorySel = NSSelectorFromString(@"accessoryHeight");
    WTGapDebugSel = NSSelectorFromString(@"debugAccessoryHeight");
    Method r=WTGapOwned(ctx,request,"d16@0:8",image), b=WTGapOwned(ctx,WTGapBandSel,"B16@0:8",image),
        h=WTGapOwned(ctx,WTGapBoundsSel,"d16@0:8",image), s=WTGapOwned(ctx,WTGapBiasSel,"B16@0:8",image),
        o=WTGapOwned(ctx,WTGapOverrideSel,"@?16@0:8",image), a=WTGapOwned(ctx,WTGapAccessorySel,"d16@0:8",image),
        d=WTGapOwned(ctx,WTGapDebugSel,"d16@0:8",image);
    Method f=WTGapOwned(ctx,NSSelectorFromString(@"keyboardContentFrameInBounds:"),
        "{CGRect={CGPoint=dd}{CGSize=dd}}48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16",image);
    Method update=WTGapOwned(ctx,NSSelectorFromString(@"updateKeyboardRect"),"v16@0:8",image);
    Method getter=WTGapOwned(NSClassFromString(@"WBInputViewController"),NSSelectorFromString(@"inputViewContext"),"@16@0:8",image);
    Ivar adjusting=class_getInstanceVariable(ctx,"_continuousAdjustment");
    if (!r || !b || !h || !s || !o || !a || !d || !f || !update || !getter ||
        !adjusting || strcmp(ivar_getTypeEncoding(adjusting),"B") ||
        ivar_getOffset(adjusting)!=112 || class_getInstanceSize(ctx)<=112) return;
    WTGapAdjustOffset=ivar_getOffset(adjusting);
    WTGapUpdateMethod=update; WTGapGetterMethod=getter; WTGapFrameMethod=f;
    WTGapOriginalFrame=(CGRect (*)(id,SEL,CGRect))method_getImplementation(f);
    WTGapOriginal = (CGFloat (*)(id,SEL))method_getImplementation(r);
    WTGapBand = (BOOL (*)(id,SEL))method_getImplementation(b);
    WTGapBounds = (CGFloat (*)(id,SEL))method_getImplementation(h);
    WTGapBias = (BOOL (*)(id,SEL))method_getImplementation(s);
    WTGapOverride = (id (*)(id,SEL))method_getImplementation(o);
    WTGapAccessory = (CGFloat (*)(id,SEL))method_getImplementation(a);
    WTGapDebug = (CGFloat (*)(id,SEL))method_getImplementation(d);
    WTGapContext = ctx; WTGapRequestMethod = r;
}

BOOL WTTopGapHasConfiguredCap(void) {
    return WTGapInstalled && atomic_load_explicit(&WTGapMode,memory_order_relaxed) >= 0;
}

// Called at keyboard appearance only when the user explicitly enabled detailed
// diagnostics. Report geometry in extension-root coordinates; no text, host ID,
// window inspection, key traversal or per-keystroke logging.
void WTTraceTopGap(UIViewController *controller, UIView *bar, UIView *board) {
    if (!WTDetailedDiagnosticsEnabled() || !controller.viewIfLoaded.window) return;
    UIView *root = controller.viewIfLoaded;
    SEL getter = NSSelectorFromString(@"inputViewContext");
    Method contextGetter = WTGapContext ? WTGapOwned(object_getClass(controller),getter,"@16@0:8",_dyld_get_image_header(0)) : NULL;
    id ctx = contextGetter ? ((id (*)(id,SEL))method_getImplementation(contextGetter))(controller,getter) : nil;
    if (!ctx || object_getClass(ctx) != WTGapContext) { WTTrace(@"额头：未确认可调的原生顶带，跟随系统"); return; }
    CGFloat original = WTGapOriginal(ctx,method_getName(WTGapRequestMethod));
    CGFloat effective = WTGapInstalled ? WTGapRequested(ctx,method_getName(WTGapRequestMethod)) : original;
    CGFloat barY = [bar isKindOfClass:UIView.class] && [bar isDescendantOfView:root] ? CGRectGetMinY([bar convertRect:bar.bounds toView:root]) : -1;
    CGFloat boardY = [board isKindOfClass:UIView.class] && [board isDescendantOfView:root] ? CGRectGetMinY([board convertRect:board.bounds toView:root]) : -1;
    double mode=atomic_load_explicit(&WTGapMode,memory_order_relaxed);
    CGFloat content=WTGapBounds(ctx,WTGapBoundsSel);
    WTTrace(@"额头(pt)：模式=%@ 值=%.1f 可调=%d 原生顶带=%d 内容高=%.1f 原生请求高=%.1f 有效请求高=%.1f 实际扩展高=%.1f 安全区顶=%.1f 顶栏Y=%.1f 键区Y=%.1f",
            mode>=100 ? @"指定" : mode>=0 ? @"旧上限" : @"原生", mode>=100 ? mode-100 : mode,
            WTGapEligible(ctx),WTGapBand(ctx,WTGapBandSel),content,original,effective,
            CGRectGetHeight(root.bounds),root.safeAreaInsets.top,barY,boardY);
}

void WTSetTopGapOptions(NSDictionary *panel, UIViewController *controller) {
    if (!WTGapContext || !NSThread.isMainThread) return;
    NSNumber *target=panel[@"extraTopBandHeight"], *limit=panel[@"extraTopBandLimit"];
    double next=-1;
    if ([target isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)target)!=CFBooleanGetTypeID() &&
        target.doubleValue>=0 && target.doubleValue<=48) next=100+target.doubleValue;
    else if (WTValidTopGapLimit(limit)) next=limit.doubleValue;
    if (next==atomic_load_explicit(&WTGapMode,memory_order_relaxed)) return;
    if (!WTGapInstalled && next>=0) {
        if (method_getImplementation(WTGapRequestMethod)!=(IMP)WTGapOriginal ||
            method_getImplementation(WTGapFrameMethod)!=(IMP)WTGapOriginalFrame) return;
        class_replaceMethod(WTGapContext,method_getName(WTGapFrameMethod),(IMP)WTGapContentFrame,
                            method_getTypeEncoding(WTGapFrameMethod));
        class_replaceMethod(WTGapContext,method_getName(WTGapRequestMethod),(IMP)WTGapRequested,
                            method_getTypeEncoding(WTGapRequestMethod));
        WTGapInstalled=YES;
    }
    atomic_store_explicit(&WTGapMode,next,memory_order_relaxed);
    // setNeedsLayout alone does NOT update WeType's existing height constraint in
    // ordinary layouts. Use its native setter path exactly once, outside the layout
    // callback, consuming only the most recent value/controller. If closed, next
    // presentation creates/refreshes the native constraint from the hooked getter.
    WTGapRefreshController=controller;
    if (!controller || WTGapRefreshQueued) return;
    WTGapRefreshQueued=YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        WTGapRefreshQueued=NO;
        UIViewController *c=WTGapRefreshController;
        if (!c.viewIfLoaded.window || ![c isKindOfClass:NSClassFromString(@"WBInputViewController")]) return;
        SEL getter=method_getName(WTGapGetterMethod), update=method_getName(WTGapUpdateMethod);
        id ctx=((id (*)(id,SEL))objc_msgSend)(c,getter);
        if (!WTGapEligible(ctx)) return;
        ((void (*)(id,SEL))objc_msgSend)(ctx,update);
        [c.viewIfLoaded setNeedsLayout];
    });
}
