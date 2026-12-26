#import "WTTheme.h"
#import <AudioToolbox/AudioToolbox.h>
#import <objc/runtime.h>
#import <string.h>
#import <stdatomic.h>

// Share IDs across categories and reloads. The feedback path never opens files.
static NSDictionary<NSURL *, NSNumber *> *WTLoadedSounds;
static NSDictionary<NSString *, NSNumber *> *WTGroupSounds;
static SystemSoundID WTClickSound;
static __weak UIView *WTPendingView;
static NSString *WTPendingGroup;
static CFTimeInterval WTPendingUntil;
static void (*WTOriginalFeedback)(id, SEL, NSUInteger, NSUInteger);

static NSNumber *WTLoadClick(NSDictionary *asset, NSMutableDictionary *loaded) {
    NSURL *url = WTAssetURL(asset);
    if (!url) return nil;
    NSNumber *cached = loaded[url] ?: WTLoadedSounds[url];
    if (cached) {
        loaded[url] = cached;
        return cached;
    }
    SystemSoundID sound = 0;
    OSStatus status = AudioServicesCreateSystemSoundID((__bridge CFURLRef)url, &sound);
    if (status == noErr && sound) {
        UInt32 respect = 1;
        status = AudioServicesSetProperty(kAudioServicesPropertyIsUISound, sizeof(sound), &sound, sizeof(respect), &respect);
        if (status == noErr) return loaded[url] = @(sound);
        AudioServicesDisposeSystemSoundID(sound);
    }
    WTLog(@"自定义音效加载失败 状态=%d", (int)status);
    return nil;
}

void WTPrepareClickSounds(NSDictionary *settings) {
    WTPendingView = nil;
    WTPendingGroup = nil;
    if (![settings[WTAudioAsset] count] && ![settings[WTAudioGroups] count]) {
        // Native-only, no full access or keyboard dismissal: don't allocate
        // empty maps or retain IDs. Shared category IDs appear once per URL.
        for (NSNumber *sound in WTLoadedSounds.objectEnumerator)
            AudioServicesDisposeSystemSoundID(sound.unsignedIntValue);
        WTClickSound = 0;
        WTGroupSounds = nil;
        WTLoadedSounds = nil;
        return;
    }
    NSMutableDictionary *loaded = [NSMutableDictionary new], *groups = [NSMutableDictionary new];
    WTClickSound = WTLoadClick(settings[WTAudioAsset], loaded).unsignedIntValue;
    for (NSString *key in settings[WTAudioGroups])
        groups[key] = WTLoadClick(settings[WTAudioGroups][key], loaded);
    for (NSURL *url in WTLoadedSounds)
        if (!loaded[url]) AudioServicesDisposeSystemSoundID(WTLoadedSounds[url].unsignedIntValue);
    WTLoadedSounds = [loaded copy];
    WTGroupSounds = [groups copy];
}

BOOL WTUsesClickGroups(void) { return WTGroupSounds.count != 0; }

void WTNoteClickKey(UIView *view, NSString *key, BOOL down) {
    if (!WTGroupSounds.count || !NSThread.isMainThread) return;
    if (!down && view != WTPendingView) return;
    WTPendingView = down ? view : nil;
    WTPendingGroup = down ? WTClickGroupForKey(key) : nil;
    WTPendingUntil = CACurrentMediaTime() + .12;
}

BOOL WTPreviewClickSound(NSDictionary *asset) {
    if (!asset) return NO;
    WTPrepareClickSounds(@{WTAudioAsset:asset});
    if (!WTClickSound) return NO;
    AudioServicesPlaySystemSound(WTClickSound);
    return YES;
}

static atomic_bool WTFeedbackNeedsPrepare;
static void (*WTOriginalCleanHaptics)(id, SEL);

static void (*WTOriginalRecreateEngine)(id, SEL, id);

static void WTRecreateHapticEngine(id engine, SEL selector, id cause) {
    NSError *error = [cause isKindOfClass:NSError.class] ? cause : nil;
    WTTrace(@"原生触感引擎请求重建 错误域=%@ 错误码=%ld", error.domain ?: @"未知", (long)error.code);
    WTOriginalRecreateEngine(engine, selector, cause);
}

static void WTCleanHaptics(id generator, SEL selector) {
    WTOriginalCleanHaptics(generator, selector);
    atomic_store_explicit(&WTFeedbackNeedsPrepare, true, memory_order_release);
    WTTrace(@"原生触感播放器已清理");
}

static void WTClickFeedback(id generator, SEL selector, NSUInteger type, NSUInteger options) {
    // The native feedback method uses bit 0 for haptics and bit 1 for sound.
    const NSUInteger sound = 1u << 1;
    if (NSThread.isMainThread) {
        if (options & 1u) {
            BOOL prepare = atomic_exchange_explicit(&WTFeedbackNeedsPrepare, false, memory_order_acq_rel);
            if (prepare) {
                SEL apply = NSSelectorFromString(@"applySettings");
                Method method = class_getInstanceMethod(object_getClass(generator), apply);
                if (method && strcmp(method_getTypeEncoding(method), "v16@0:8") == 0) {
                    ((void (*)(id, SEL))method_getImplementation(method))(generator, apply);
                    WTTrace(@"已按原生设置重新准备触感播放器");
                }
            }
        }
        if (WTDetailedDiagnosticsEnabled()) {
            static NSInteger lastOptions = -1;
            static NSTimeInterval lastTime;
            NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
            if ((now - lastTime >= 10 || lastOptions != (NSInteger)options) && now - lastTime >= 1) {
                lastOptions = (NSInteger)options;
                lastTime = now;
                WTTrace(@"按键反馈请求 震动=%d 声音=%d 自定义声音=%d", !!(options & 1u), !!(options & sound), WTClickSound != 0 || WTUsesClickGroups());
            }
        }
    }
    SystemSoundID selected = 0;
    if (NSThread.isMainThread && type <= 2 && (options & sound)) {
        selected = WTClickSound;
        if (WTPendingGroup && WTPendingView && CACurrentMediaTime() <= WTPendingUntil)
            selected = WTGroupSounds[WTPendingGroup].unsignedIntValue ?: selected;
        WTPendingView = nil;
        WTPendingGroup = nil;
        if (selected) {
            options &= ~sound;
        }
    }
    WTOriginalFeedback(generator, selector, type, options);
    // Native tactile feedback does not wait behind an optional custom click.
    if (selected) AudioServicesPlaySystemSound(selected);
}

void WTInstallClickSound(void) {
    Class generator = NSClassFromString(@"WBFeedbackGenerator");
    SEL selector = NSSelectorFromString(@"impactFeedback:options:");
    Method method = generator ? class_getInstanceMethod(generator, selector) : NULL;
    if (method && strcmp(method_getTypeEncoding(method), "v32@0:8Q16Q24") == 0) {
        WTOriginalFeedback = (void (*)(id, SEL, NSUInteger, NSUInteger))WTReplaceMethod(
            generator, selector, (IMP)WTClickFeedback, 'v', 4);
    }
    SEL cleanup = NSSelectorFromString(@"cleanHapticPlayerData");
    Method clean = generator ? class_getInstanceMethod(generator, cleanup) : NULL;
    if (WTOriginalFeedback && clean && strcmp(method_getTypeEncoding(clean), "v16@0:8") == 0)
        WTOriginalCleanHaptics = (void (*)(id, SEL))WTReplaceMethod(generator, cleanup, (IMP)WTCleanHaptics, 'v', 2);
    Class engine = NSClassFromString(@"WBHapticEngine");
    SEL recreate = NSSelectorFromString(@"recreateEngineWithError:");
    Method rebuild = engine ? class_getInstanceMethod(engine, recreate) : NULL;
    if (rebuild && strcmp(method_getTypeEncoding(rebuild), "v24@0:8@16") == 0)
        WTOriginalRecreateEngine = (void (*)(id, SEL, id))WTReplaceMethod(engine, recreate, (IMP)WTRecreateHapticEngine, 'v', 3);
    WTLog(@"按键音回调已安装=%d", WTOriginalFeedback != NULL);
}
