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
        WTLog(@"custom click could not load status=%d", (int)result);
        return;
    }
    UInt32 respectSoundPreferences = 1;
    result = AudioServicesSetProperty(kAudioServicesPropertyIsUISound, sizeof(sound), &sound,
                                      sizeof(respectSoundPreferences), &respectSoundPreferences);
    if (result != noErr) {
        AudioServicesDisposeSystemSoundID(sound);
        WTLog(@"custom click preference setup failed status=%d", (int)result);
        return;
    }
    WTLoadedSoundURL = url;
    WTClickSound = sound;
    WTLog(@"custom click ready");
}

BOOL WTPreviewClickSound(NSDictionary *asset) {
    WTPrepareClickSound(asset);
    if (!WTClickSound) return NO;
    AudioServicesPlaySystemSound(WTClickSound);
    return YES;
}

static void WTClickFeedback(id generator, SEL selector, NSUInteger type, NSUInteger options) {
    // The native feedback method uses bit 0 for haptics and bit 1 for sound.
    const NSUInteger sound = 1u << 1;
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
    WTLog(@"custom click hook=%d", WTOriginalFeedback != NULL);
}
