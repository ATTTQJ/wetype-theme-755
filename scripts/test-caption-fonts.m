#import "../Sources/WTCaptionFont.h"

static void WTRequire(BOOL condition, NSString *message) {
    if (condition) return;
    fprintf(stderr, "%s\n", message.UTF8String);
    exit(1);
}

int main(void) {
    @autoreleasepool {
        NSString *logo = @"11111111-1111-4111-8111-111111111111.ttf";
        NSString *space = @"22222222-2222-4222-8222-222222222222.otf";
        NSString *newLogo = @"33333333-3333-4333-8333-333333333333.ttf";
        NSString *newSpace = @"44444444-4444-4444-8444-444444444444.otf";
        WTRequire(WTValidatedCaptionFontFile(logo) && WTValidatedCaptionFontFile(space), @"Accept managed font identifiers");
        WTRequire(!WTValidatedCaptionFontFile(@"../11111111-1111-4111-8111-111111111111.ttf") &&
                  !WTValidatedCaptionFontFile(@"11111111-1111-4111-8111-111111111111.wav") &&
                  !WTValidatedCaptionFontFile(@{@"file":logo}), @"Reject paths, audio identifiers and invalid types");

        NSDictionary *old = @{WTLogoKey:@{@"mode":@2, @"text":@"WeType"}, WTSpaceKey:@{@"mode":@1, @"text":@"空格"}};
        NSMutableDictionary *validated = [old mutableCopy];
        WTRewriteCaptionFontReferences(validated, ^NSString *(__unused NSString *key, NSString *filename) {
            return filename;
        });
        WTRequire([validated isEqual:old], @"Legacy captions keep their text and use the global font");

        NSDictionary *original = @{WTLogoKey:@{@"text":@"WeType", WTCaptionFontFile:logo},
                                   WTSpaceKey:@{@"text":@"空格", WTCaptionFontFile:space},
                                   @"audioAsset":@{@"file":@"unrelated.wav"}};
        NSMutableDictionary *staged = [original mutableCopy];
        NSDictionary *replacement = @{logo:newLogo, space:newSpace};
        WTRewriteCaptionFontReferences(staged, ^NSString *(__unused NSString *key, NSString *filename) {
            return replacement[filename];
        });
        WTRequire([staged[WTLogoKey][WTCaptionFontFile] isEqual:newLogo] &&
                  [staged[WTSpaceKey][WTCaptionFontFile] isEqual:newSpace], @"Restore each caption to its new asset");
        WTRequire([staged[@"audioAsset"] isEqual:original[@"audioAsset"]], @"Font mapping leaves audio intact");

        WTRewriteCaptionFontReferences(staged, ^NSString *(__unused NSString *key, NSString *filename) {
            return [filename isEqual:newLogo] ? nil : filename;
        });
        WTRequire(!staged[WTLogoKey][WTCaptionFontFile] && [staged[WTSpaceKey][WTCaptionFontFile] isEqual:newSpace] &&
                  [staged[WTLogoKey][@"text"] isEqual:@"WeType"], @"Removing a font only resets its own caption reference");

        NSMutableDictionary *withoutFonts = [old mutableCopy];
        WTRewriteCaptionFontReferences(withoutFonts, ^NSString *(NSString *key, __unused NSString *filename) {
            return original[key][WTCaptionFontFile];
        });
        WTRequire([withoutFonts[WTLogoKey][WTCaptionFontFile] isEqual:logo] &&
                  [withoutFonts[WTSpaceKey][WTCaptionFontFile] isEqual:space], @"A restore excluding fonts keeps local selections");
        WTSetLogoSystemFont(withoutFonts, YES);
        WTRequire(WTLogoUsesSystemFont(withoutFonts[WTLogoKey]) && !withoutFonts[WTLogoKey][WTCaptionFontFile] &&
                  [withoutFonts[WTSpaceKey][WTCaptionFontFile] isEqual:space], @"System font replaces only the Logo font selection");
        NSMutableDictionary *export = [withoutFonts mutableCopy];
        WTSetLogoSystemFont(export, NO);
        WTRequire(!export[WTLogoKey][WTLogoSystemFont] && [export[WTLogoKey][@"text"] isEqual:@"WeType"],
                  @"Export without fonts removes the Logo font override but preserves the caption");
        WTSetLogoSystemFont(export, WTLogoUsesSystemFont(withoutFonts[WTLogoKey]));
        WTRequire(WTLogoUsesSystemFont(export[WTLogoKey]), @"Restore without fonts keeps the local Logo system font");
        puts("Caption font reference tests passed");
    }
    return 0;
}
