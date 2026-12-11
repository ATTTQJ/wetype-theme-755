#import "WTTheme.h"
#import <AudioToolbox/AudioToolbox.h>
#import <objc/runtime.h>
#import <string.h>

static NSURL *WTLoadedSoundURL;
static SystemSoundID WTClickSound;
static void (*WTOriginalFeedback)(id, SEL, NSUInteger, NSUInteger);

void WTPrepareClickSound(NSDictionary *asset) {
    NSURL *url = WTAssetURL(asset);
    if (url == WTLoadedSoundURL || [url isEqual:WTLoadedSoundURL]) return;
    if (WTClickSound) AudioServicesDisposeSystemSoundID(WTClickSound);
    WTClickSound = 0;
    WTLoadedSoundURL = nil;
    if (!url) return;

    SystemSoundID sound = 0;
    OSStatus result = AudioServicesCreateSystemSoundID((__bridge CFURLRef)url, &sound);
    if (result != noErr || !sound) {
        WTLog(@"自定义音效加载失败 状态=%d", (int)result);
        return;
    }
    UInt32 respectSoundPreferences = 1;
    result = AudioServicesSetProperty(kAudioServicesPropertyIsUISound, sizeof(sound), &sound,
                                      sizeof(respectSoundPreferences), &respectSoundPreferences);
    if (result != noErr) {
        AudioServicesDisposeSystemSoundID(sound);
        WTLog(@"自定义音效设置失败 状态=%d", (int)result);
        return;
    }
    WTLoadedSoundURL = url;
    WTClickSound = sound;
    WTLog(@"自定义音效已就绪");
}

BOOL WTPreviewClickSound(NSDictionary *asset) {
    WTPrepareClickSound(asset);
    if (!WTClickSound) return NO;
    AudioServicesPlaySystemSound(WTClickSound);
    return YES;
}

static BOOL WTFeedbackNeedsPrepare;
static void (*WTOriginalCleanHaptics)(id, SEL);

static void (*WTOriginalRecreateEngine)(id, SEL, id);

static void WTRecreateHapticEngine(id engine, SEL selector, id cause) {
    NSError *error = [cause isKindOfClass:NSError.class] ? cause : nil;
    WTTrace(@"原生触感引擎请求重建 错误域=%@ 错误码=%ld", error.domain ?: @"未知", (long)error.code);
    WTOriginalRecreateEngine(engine, selector, cause);
}

static void WTCleanHaptics(id generator, SEL selector) {
    WTOriginalCleanHaptics(generator, selector);
    @synchronized (generator) { WTFeedbackNeedsPrepare = YES; }
    WTTrace(@"原生触感播放器已清理");
}

static void WTClickFeedback(id generator, SEL selector, NSUInteger type, NSUInteger options) {
    // The native feedback method uses bit 0 for haptics and bit 1 for sound.
    const NSUInteger sound = 1u << 1;
    if (NSThread.isMainThread) {
        if (options & 1u) {
            BOOL prepare;
            @synchronized (generator) {
                prepare = WTFeedbackNeedsPrepare;
                WTFeedbackNeedsPrepare = NO;
            }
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
                WTTrace(@"按键反馈请求 震动=%d 声音=%d 自定义声音=%d", !!(options & 1u), !!(options & sound), WTClickSound != 0);
            }
        }
    }
    if (NSThread.isMainThread && (options & sound) && type <= 2 && WTClickSound) {
        AudioServicesPlaySystemSound(WTClickSound);
        options &= ~sound;
    }
    WTOriginalFeedback(generator, selector, type, options);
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
