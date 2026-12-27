#import "../Sources/WTAssetStore.h"
#import "../Sources/WTBackupArchive.h"
#import "../Sources/WTPrivateBackup.h"
#import "../Sources/WTSkinDocument.h"
#import "../Sources/WTSkinArchive.h"
#import "../Sources/WTNativeSettingsFile.h"
#import "../Sources/WTCaptionFont.h"

NSString *const WTVersion = @"test";
#import "../Sources/WTKeyLayout.h"
#import "../Sources/WTThemeModel.h"

static NSURL *WTTestRoot;

static void WTRequire(BOOL result, NSString *description) {
    if (result) return;
    NSLog(@"FAIL: %@", description);
    exit(1);
}

NSURL *WTContainerURL(void) {
    return WTTestRoot;
}

// UIKit and media decoding are tested on iPhone. Use the real archive and asset
// paths here, and make the importer assign a new name as it does on iPhone.
NSDictionary *WTImportThemeAsset(NSURL *source, WTAssetKind kind, NSError **error) {
    return WTImportAssetAt(source, kind, WTAssetDirectory(), error);
}

NSDictionary *WTImportAssetAt(NSURL *source, WTAssetKind kind, NSURL *directory, NSError **error) {
    NSDictionary *asset = @{@"file":[NSUUID.UUID.UUIDString stringByAppendingPathExtension:source.pathExtension],
                             @"name":source.lastPathComponent, @"postScript":kind == WTAssetFont ? @"TestFont" : @""};
    NSURL *destination = [directory URLByAppendingPathComponent:asset[@"file"]];
    return [NSFileManager.defaultManager copyItemAtURL:source toURL:destination error:error] ? asset : nil;
}

static NSDictionary *WTMakeAsset(NSString *extension, NSString *name) {
    NSDictionary *asset = @{@"file":[NSUUID.UUID.UUIDString stringByAppendingPathExtension:extension],
                             @"name":name, @"postScript":@""};
    WTRequire([[name dataUsingEncoding:NSUTF8StringEncoding] writeToURL:WTAssetURL(asset) atomically:YES],
              @"create asset fixture");
    return asset;
}

static BOOL WTSameAssetBytes(NSDictionary *first, NSDictionary *second) {
    NSData *left = [NSData dataWithContentsOfURL:WTAssetURL(first)];
    NSData *right = [NSData dataWithContentsOfURL:WTAssetURL(second)];
    return left.length && [left isEqual:right];
}

static void WTWriteArchive(NSDictionary *archive, NSURL *url) {
    NSData *bytes = [NSPropertyListSerialization dataWithPropertyList:archive
                         format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    WTRequire([bytes writeToURL:url atomically:YES], @"write archive fixture");
}

static NSDictionary *WTTestSurface(NSDictionary *asset) {
    return @{@"file":asset[@"file"], @"mode":@"slice", @"inset":@20, @"opacity":@0.75};
}

static NSDictionary *WTTestLayer(NSDictionary *asset) {
    NSMutableDictionary *item = [@{@"x":@.17, @"y":@.89, @"size":@.24, @"angle":@(-45), @"opacity":@.65} mutableCopy];
    if (asset) item[@"file"] = asset[@"file"];
    else {
        item[@"text"] = @"测试文字";
        item[@"color"] = @[@.2,@.3,@.7,@1];
    }
    return [item copy];
}

static NSDictionary *WTTestAmbient(void) {
    return @{@"light":@{@"flow":@"drift", @"particles":@"snow", @"color":@[@1,@1,@1,@.8],
                         @"strength":@.6, @"speed":@.75, @"density":@.25},
             @"dark":@{@"flow":@"pulse", @"particles":@"stars", @"color":@[@.3,@.4,@.9,@1],
                        @"strength":@.5, @"speed":@2, @"density":@1}};
}

static NSDictionary *WTTestRegions(void) {
    return @{@"panel":@{@"extraTopBandLimit":@6.5, @"radius":@30, @"top":@4, @"inset":@6, @"border":@.75, @"darkStroke":@[@1,@1,@1,@.3]},
             @"toolbar":@{@"hidden":@YES, @"logoHidden":@YES, @"height":@32, @"idle":@YES, @"compact":@18},
             @"return":@{@"enabled":@YES, @"lightActive":@[@0,@.4,@1,@1], @"lightEmpty":@[@1,@1,@1,@1]},
             @"candidate":@{@"spacing":@4, @"darkPending":@[@.9,@.9,@.9,@1], @"size":@19, @"lightInk":@[@0,@0,@0,@1], @"lightFocus":@[@1,@1,@1,@.8]}};
}

static NSDictionary *WTTestVisualRegions(void) {
    NSMutableDictionary *regions = [WTTestRegions() mutableCopy];
    NSMutableDictionary *panel = [regions[@"panel"] mutableCopy];
    [panel removeObjectForKey:@"extraTopBandLimit"];
    NSMutableDictionary *toolbar = [regions[@"toolbar"] mutableCopy];
    [toolbar removeObjectForKey:@"idle"];
    regions[@"panel"] = [panel copy];
    regions[@"toolbar"] = [toolbar copy];
    return [regions copy];
}

static NSDictionary *WTTestLegend(void) {
    return @{@"main":@{@"font":@"heavy", @"size":@17, @"case":@"upper", @"y":@65},
             @"hint":@{@"text":@"字", @"size":@9, @"x":@75, @"y":@20, @"light":@[@0,@0,@0,@.45]},
             @"extra":@{@"text":@"AB", @"font":@"mono", @"size":@6, @"dark":@[@1,@1,@1,@.9]}};
}

static NSDictionary *WTTestMaterial(void) {
    return @{@"stroke":@{@"color":@[@1,@1,@1,@.7], @"size":@.5},
             @"light":@{@"color":@[@1,@1,@1,@.25], @"size":@40},
             @"shade":@{@"color":@[@0,@0,@0,@.16], @"size":@3, @"y":@(-1)},
             @"lines":@{@"color":@[@0,@0,@0,@.06], @"size":@3}};
}

static NSDictionary *WTTestTile(NSDictionary *asset) {
    return @{@"file":asset[@"file"], @"mode":@"tile", @"tileWidth":@12, @"inset":@20, @"opacity":@.8};
}

static NSDictionary *WTTestMotion(void) {
    return @{@"press":@"spring", @"effect":@"ripple", @"duration":@240, @"strength":@.65,
             @"color":@[@.1,@.7,@.65,@.85]};
}

static void WTTestBackup(void) {
    NSDictionary *cap = WTMakeAsset(@"png", @"cap");
    NSDictionary *wall = WTMakeAsset(@"png", @"wall");
    NSDictionary *gradient = @{@"from":@[@0,@0,@1,@1], @"to":@[@1,@1,@1,@0], @"angle":@135, @"opacity":@1};
    NSDictionary *icon = WTMakeAsset(@"png", @"exported icon");
    NSDictionary *font = WTMakeAsset(@"ttf", @"exported font");
    NSDictionary *sound = WTMakeAsset(@"wav", @"exported sound");
    NSDictionary *deviceFont = WTMakeAsset(@"otf", @"device font");
    NSDictionary *deviceSound = WTMakeAsset(@"caf", @"device sound");

    NSMutableDictionary *source = [WTDefaults() mutableCopy];
    source[WTEnabled] = @YES;
    source[WTKeyRemovals] = @{@"5":@{@"ini:CHANGE":@"space"}, @"1":@{@"ini:ABC":@"gap"}};
    source[WTKeyHitAreas] = @{@"5":@{@"ini:A":@[@.1,@.05,@.8,@.9]}};
    source[WTSkinAmbient] = WTTestAmbient();
    source[WTSkinRegions] = WTTestRegions();
    source[WTSkinLegends] = @{@"5":@{@"ini:A":WTTestLegend()}};
    source[WTSkinMaterials] = @{@"dark.background":WTTestMaterial(), @"key.5.ini:A.light.pressed":WTTestMaterial()};
    source[WTSkinSurfaces] = @{@"light.background":WTTestTile(wall), @"dark.background":gradient,
        @"key.5.ini:A.light.fill":WTTestSurface(cap), @"key.5.ini:B.dark.pressed":WTTestSurface(cap)};
    NSDictionary *sticker = WTMakeAsset(@"png", @"sticker");
    NSDictionary *text = WTTestLayer(nil);
    source[WTSkinLayers] = @{@"5.light":@[WTTestLayer(sticker), text, WTTestLayer(cap)],
                             @"1.dark":@[WTTestLayer(sticker)], @"1.light":@[WTTestLayer(cap)]};
    source[WTExpandClipboard] = @YES;
    source[WTIdleToolsVisible] = @NO;
    source[WTIdleToolsTapAction] = @"voice";
    source[WTIdleToolsSwipeAction] = @"clipboard";
    source[WTIdleToolsFollowIcon] = @NO;
    source[WTSkinMotion] = WTTestMotion();
    source[WTSkinGlass] = @{@"panel":@1, @"keys":@2, @"function":@1};
    source[WTKeyAppearance] = @{@"5":@{@"ini:A":@{@"radius":@0, @"shadow":@{@"opacity":@0.35}}}};
    source[WTCustomColors] = @{@"key.5.ini:A.light.fill":@[@1,@0,@0,@0]};
    source[WTRadius] = @12;
    source[WTLetterKeyCapScale] = @125;
    source[WTFunctionKeyCapScale] = @80;
    source[WTSpaceKeyCapScale] = @140;
    source[WTKeyCapOverrides] = @{@"5":@{@"ini:A":@137, @"ini:CHANGE":@60}};
    source[WTIconAssets] = @{@"emoji":icon, @"idleTools":icon};
    source[@"elementMetrics"] = @{@"idleTools.iconSize":@24, @"idleTools.shiftX":@(-4), @"idleTools.shiftY":@3};
    source[WTFont] = @2;
    source[WTFontAsset] = font;
    source[WTFontLibrary] = @[font];
    source[WTLogoKey] = @{WTLogoSystemFont:@YES};
    source[WTSpaceKey] = @{WTCaptionFontFile:font[@"file"]};
    NSDictionary *spaceSound = WTMakeAsset(@"aif", @"space sound");
    source[WTAudioGroups] = @{@"delete":sound, @"space":spaceSound, @"return":spaceSound};
    source[WTAudioAsset] = sound;
    source[WTAudioLibrary] = @[sound];
    source[WTRevision] = NSUUID.UUID.UUIDString;
    source[WTLiveApply] = @YES;

    NSMutableDictionary *local = [WTDefaults() mutableCopy];
    local[WTFont] = @1;
    local[WTLetterKeyCapScale] = @75;
    local[WTFontAsset] = deviceFont;
    local[WTFontLibrary] = @[deviceFont];
    local[WTLogoKey] = @{WTCaptionFontFile:deviceFont[@"file"]};
    local[WTAudioGroups] = @{@"typing":deviceSound};
    local[WTAudioAsset] = deviceSound;
    local[WTAudioLibrary] = @[deviceSound];

    for (NSUInteger options = 0; options < 4; options++) {
        BOOL includesFonts = (options & 1) != 0, includesAudio = (options & 2) != 0;
        NSError *error = nil;
        NSUInteger missing = NSNotFound;
        NSURL *archive = WTExportBackup(source, includesFonts, includesAudio, &missing, &error);
        WTRequire(archive && !error && missing == 0, @"export all four font and sound combinations");
        NSMutableArray<NSURL *> *created = [NSMutableArray new];
        NSDictionary *restored = WTStageBackup(archive, local, created, NULL, &error);
        WTRequire(restored && !error, @"stage exported archive");
        WTRequire([restored[WTSkinGlass] isEqual:source[WTSkinGlass]], @"glass independent of font and sound options");
        WTRequire([restored[WTSkinMotion] isEqual:WTTestMotion()], @"motion is independent of fonts and sounds");
        WTRequire([restored[WTExpandClipboard] isEqual:@YES], @"clipboard option travels without history");
        WTRequire([restored[WTKeyAppearance] isEqual:source[WTKeyAppearance]] &&
                  [restored[WTCustomColors] isEqual:source[WTCustomColors]], @"keep skin colors, zero corner and shadow");
        WTRequire([restored[WTRadius] isEqual:source[WTRadius]] && [restored[WTLetterKeyCapScale] isEqual:@125] &&
                  [restored[WTFunctionKeyCapScale] isEqual:@80] && [restored[WTSpaceKeyCapScale] isEqual:@140] &&
                  [restored[WTKeyCapOverrides] isEqual:source[WTKeyCapOverrides]] && !restored[WTRevision] && !restored[WTLiveApply],
                  @"portable settings round trip without a live revision");
        WTRequire(WTSameAssetBytes(icon, restored[WTIconAssets][@"emoji"]), @"icon payload survives");
        WTRequire([restored[WTIdleToolsTapAction] isEqual:@"voice"] &&
                  [restored[WTIdleToolsSwipeAction] isEqual:@"clipboard"] &&
                  [restored[WTIdleToolsFollowIcon] isEqual:@NO], @"independent shortcut mappings survive every backup mode");
        WTRequire([restored[WTIdleToolsVisible] isEqual:@NO] && WTSameAssetBytes(icon, restored[WTIconAssets][@"idleTools"]) &&
                  [restored[@"elementMetrics"] isEqual:source[@"elementMetrics"]], @"idle tools icon, size and position survive");
        NSDictionary *effects = restored[WTSkinSurfaces];
        WTRequire([restored[WTKeyRemovals] isEqual:source[WTKeyRemovals]], @"removed keys independent of sound and font");
        WTRequire([restored[WTKeyHitAreas] isEqual:source[WTKeyHitAreas]], @"touch areas survive all four backup modes");
        WTRequire([restored[WTSkinAmbient] isEqual:WTTestAmbient()], @"ambient animation independent of media choices");
        WTRequire([restored[WTSkinRegions] isEqual:WTTestRegions()], @"regions independent of font and sound libraries");
        WTRequire([restored[WTSkinLegends] isEqual:source[WTSkinLegends]], @"legends independent of font and sound libraries");
        WTRequire([restored[WTSkinMaterials] isEqual:source[WTSkinMaterials]] &&
                  [effects[@"light.background"][@"tileWidth"] isEqual:@12] &&
                  [effects[@"light.background"][@"mode"] isEqual:@"tile"], @"tile and material survive all backup modes");
        NSDictionary *texture = effects[@"key.5.ini:A.light.fill"];
        WTRequire([effects[@"dark.background"] isEqual:gradient] && [texture[@"inset"] isEqual:@20] &&
                  [texture isEqual:effects[@"key.5.ini:B.dark.pressed"]] &&
                  ![texture[@"file"] isEqual:cap[@"file"]] && WTSameAssetBytes(cap, texture) &&
                  WTSameAssetBytes(wall, effects[@"light.background"]), @"remap shared textures once and preserve gradients");
        NSArray *stack = restored[WTSkinLayers][@"5.light"];
        WTRequire(stack.count == 3 && [stack[1] isEqual:text] && [stack[0][@"angle"] isEqual:@(-45)] &&
                  WTSameAssetBytes(sticker, stack[0]) && ![stack[0][@"file"] isEqual:sticker[@"file"]] &&
                  [stack[0] isEqual:restored[WTSkinLayers][@"1.dark"][0]] &&
                  [stack[2][@"file"] isEqual:texture[@"file"]] && WTLayerImageNames(restored).count == 2,
                  @"preserve order, coordinates and cross-panel image reuse");
        WTRequire(created.count == 4u + includesFonts + 2u * includesAudio, @"only included assets are imported");
        WTRequire([restored[WTFont] isEqual:(includesFonts ? source[WTFont] : local[WTFont])], @"font style selection");
        if (includesFonts) {
            WTRequire(WTSameAssetBytes(font, restored[WTFontAsset]), @"font payload survives");
            WTRequire([restored[WTFontLibrary] isEqual:@[restored[WTFontAsset]]], @"font library rebuilt");
        } else {
            WTRequire([restored[WTFontAsset] isEqual:deviceFont] && [restored[WTFontLibrary] isEqual:@[deviceFont]],
                      @"omitted font keeps selection and library");
        }
        WTRequire(WTLogoUsesSystemFont(restored[WTLogoKey]) == includesFonts, @"Logo system selection");
        WTRequire(includesFonts ? [restored[WTSpaceKey][WTCaptionFontFile] isEqual:restored[WTFontAsset][@"file"]] :
                  [restored[WTLogoKey][WTCaptionFontFile] isEqual:deviceFont[@"file"]], @"caption reference remapped or kept");
        if (includesAudio) {
            WTRequire(WTSameAssetBytes(spaceSound, restored[WTAudioGroups][@"space"]) &&
                      [restored[WTAudioGroups][@"space"] isEqual:restored[WTAudioGroups][@"return"]] &&
                      [restored[WTAudioGroups][@"delete"] isEqual:restored[WTAudioAsset]], @"remap unique sound files once");
            WTRequire(WTSameAssetBytes(sound, restored[WTAudioAsset]), @"sound payload survives");
            WTRequire([restored[WTAudioLibrary] isEqual:@[restored[WTAudioAsset]]], @"sound library rebuilt");
        } else {
            WTRequire([restored[WTAudioGroups] isEqual:local[WTAudioGroups]], @"omitted audio keeps local groups");
            WTRequire([restored[WTAudioAsset] isEqual:deviceSound] && [restored[WTAudioLibrary] isEqual:@[deviceSound]],
                      @"omitted sound keeps selection and library");
        }

        BOOL failSave = options == 3;
        NSURL *settingsFile = [WTTestRoot URLByAppendingPathComponent:failSave ? @"missing/Theme.plist" : @"Theme.plist"];
        __block BOOL called = NO;
        BOOL saved = WTCommitBackupRestore(restored, created, ^BOOL(NSDictionary *values) {
            called = YES;
            return [values writeToURL:settingsFile error:nil];
        });
        WTRequire(called && saved == !failSave, @"use the application save callback result");
        for (NSURL *file in created)
            WTRequire([NSFileManager.defaultManager fileExistsAtPath:file.path] == !failSave,
                      @"successful restore keeps staged assets; failed save rolls back");
        WTRequire(WTSameAssetBytes(deviceFont, deviceFont) && WTSameAssetBytes(deviceSound, deviceSound),
                  @"restore never deletes preexisting assets");
        [NSFileManager.defaultManager removeItemAtURL:archive.URLByDeletingLastPathComponent error:nil];
    }

    WTRequire([NSFileManager.defaultManager removeItemAtURL:WTAssetURL(spaceSound) error:NULL], @"simulate absent sound");
    NSUInteger missingSounds = 0;
    NSURL *audioFile = WTExportBackup(source, NO, YES, &missingSounds, NULL);
    NSMutableArray *stagedAudio = [NSMutableArray new];
    NSDictionary *pruned = WTStageBackup(audioFile, local, stagedAudio, NULL, NULL);
    WTRequire(missingSounds == 1 && [pruned[WTAudioGroups] count] == 1 &&
              WTSameAssetBytes(sound, pruned[WTAudioGroups][@"delete"]), @"prune all missing aliases only");
    WTCommitBackupRestore(pruned, stagedAudio, ^BOOL(__unused NSDictionary *values) { return NO; });
    [NSFileManager.defaultManager removeItemAtURL:audioFile.URLByDeletingLastPathComponent error:nil];
    WTRequire([NSFileManager.defaultManager removeItemAtURL:WTAssetURL(cap) error:NULL], @"simulate absent texture");
    NSUInteger absent = 0;
    NSURL *incomplete = WTExportBackup(source, NO, NO, &absent, NULL);
    NSMutableArray *imported = [NSMutableArray new];
    NSDictionary *available = WTStageBackup(incomplete, local, imported, NULL, NULL);
    WTRequire(absent == 1 && [available[WTSkinSurfaces] count] == 2 &&
              [available[WTSkinSurfaces][@"dark.background"] isEqual:gradient] &&
              WTSameAssetBytes(wall, available[WTSkinSurfaces][@"light.background"]), @"prune only missing texture references");
    NSArray *remaining = available[WTSkinLayers][@"5.light"];
    WTRequire(remaining.count == 2 && WTSameAssetBytes(sticker, remaining[0]) && [remaining[1] isEqual:text] &&
              !available[WTSkinLayers][@"1.light"], @"missing image prunes its own layers and empty groups only");
    WTCommitBackupRestore(nil, imported, nil);
    [NSFileManager.defaultManager removeItemAtURL:incomplete.URLByDeletingLastPathComponent error:NULL];
    [source removeObjectForKey:WTSkinSurfaces];
    [source removeObjectForKey:WTSkinLayers];

    // A missing global font must not discard an independently referenced caption font.
    NSMutableDictionary *partial = [source mutableCopy];
    NSDictionary *missingFont = @{@"file":[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"ttf"]};
    partial[WTFontAsset] = missingFont;
    partial[WTFontLibrary] = @[missingFont];
    NSUInteger omitted = 0;
    NSURL *partialFile = WTExportBackup(partial, YES, NO, &omitted, NULL);
    WTRequire(partialFile && omitted == 1, @"report a missing font");
    NSMutableArray *partialAssets = [NSMutableArray new];
    WTBackupKinds kinds = 0;
    NSDictionary *partialResult = WTStageBackup(partialFile, local, partialAssets, &kinds, NULL);
    WTRequire(partialResult && kinds == WTBackupFonts && WTLogoUsesSystemFont(partialResult[WTLogoKey]),
              @"independent caption choices keep the font category");
    WTRequire(WTSameAssetBytes(font, @{@"file":partialResult[WTSpaceKey][WTCaptionFontFile]}),
              @"retained caption font payload survives missing global font");
    WTCommitBackupRestore(nil, partialAssets, nil);
    [NSFileManager.defaultManager removeItemAtURL:partialFile.URLByDeletingLastPathComponent error:NULL];

    NSURL *legacy = [WTTestRoot URLByAppendingPathComponent:@"old.wetypebackup"];
    NSDictionary *legacyArchive = @{@"format":@"WeTypeThemeConfiguration", @"schema":@1, @"appVersion":@"0.3.10",
        @"settings":@{WTRadius:@8}, @"files":@{}, @"includesFonts":@NO, @"includesSounds":@NO};
    WTWriteArchive(legacyArchive, legacy);
    NSMutableArray<NSURL *> *created = [NSMutableArray new];
    NSDictionary *restored = WTStageBackup(legacy, local, created, NULL, nil);
    WTRequire([restored[WTKeyRemovals] isEqual:@{}], @"older backups keep every key");
    WTRequire([restored[WTKeyHitAreas] isEqual:@{}], @"legacy backup uses full key targets");
    WTRequire([restored[WTLetterKeyCapScale] isEqual:@100] && [restored[WTFunctionKeyCapScale] isEqual:@100] &&
              [restored[WTSpaceKeyCapScale] isEqual:@100] && ![restored[WTKeyCapOverrides] count], @"legacy backup retains original keycap sizes");
    WTRequire([restored[WTSkinAmbient] isEqual:@{}] && [restored[WTAudioGroups] isEqual:local[WTAudioGroups]],
              @"legacy stays static and preserves omitted local audio");
    WTRequire([restored[WTSkinRegions] isEqual:@{}], @"legacy backups leave native bars intact");
    WTRequire([restored[WTSkinLegends] isEqual:@{}], @"legacy backups have native labels");
    WTRequire([restored[WTSkinMaterials] isEqual:@{}], @"legacy backup has no materials");
    WTRequire([restored[WTSkinGlass] isEqual:@{}], @"legacy backup has no glass");
    WTRequire([restored[WTSkinMotion] isEqual:@{}], @"legacy backup keeps motion off");
    WTRequire([restored[WTSkinLayers] isEqual:@{}], @"legacy backup defaults to no overlays");
    WTRequire([restored[WTSkinSurfaces] isEqual:@{}], @"legacy themes use plain colors");
    WTRequire([restored[WTExpandClipboard] isEqual:@NO], @"old backup defaults to native folding");
    WTRequire([restored[WTIdleToolsVisible] isEqual:@YES], @"old backup shows idle tools by default");
    WTRequire([restored[WTIdleToolsTapAction] isEqual:@"open"] &&
              [restored[WTIdleToolsSwipeAction] isEqual:@"open"] &&
              [restored[WTIdleToolsFollowIcon] isEqual:@YES], @"old backup keeps native default shortcut behavior");
    WTRequire(!WTKeyRadiusOverride(restored[WTKeyAppearance][@"5"], @"1:A"), @"legacy keys inherit global corner");
    WTRequire([restored[WTRadius] isEqual:@8] && [restored[WTKeyLayouts] isEqual:@{}] &&
              [restored[WTKeyShadowMode] isEqual:@YES] && [restored[WTFontAsset] isEqual:deviceFont] &&
              [restored[WTAudioAsset] isEqual:deviceSound] && !created.count, @"restore older schema-1 shape");

    NSMutableDictionary *later = [local mutableCopy];
    later[WTFontAsset] = font;
    later[WTFontLibrary] = @[font];
    NSMutableDictionary *pending = [restored mutableCopy];
    WTPreserveOmittedBackupAssets(pending, later, 0);
    WTRequire([pending[WTFontAsset] isEqual:font] && [pending[WTFontLibrary] isEqual:@[font]],
              @"finish restore with the latest local selection");

    NSError *error = nil;
    NSMutableDictionary *bad = [legacyArchive mutableCopy];
    bad[@"schema"] = @99;
    WTWriteArchive(bad, legacy);
    WTRequire(!WTStageBackup(legacy, local, created, NULL, &error) && error && !created.count, @"reject newer schema");

    bad[@"schema"] = @1;
    bad[@"settings"] = @{WTKeyCapScale:@85};
    WTWriteArchive(bad, legacy);
    NSDictionary *legacyCaps = WTStageBackup(legacy, local, created, NULL, NULL);
    WTRequire([legacyCaps[WTLetterKeyCapScale] isEqual:@85] && [legacyCaps[WTFunctionKeyCapScale] isEqual:@85] &&
              [legacyCaps[WTSpaceKeyCapScale] isEqual:@85] && !legacyCaps[WTKeyCapScale], @"migrate 0.5.2 global size");
    for (NSNumber *scale in @[@50, @75, @85, @100, @113, @150])
        WTRequire([WTValidatedSettings(@{WTLetterKeyCapScale:scale})[WTLetterKeyCapScale] isEqual:scale], @"valid continuous cap sizes");
    for (id invalid in @[@49, @151, @85.5, @YES, @"85", @{}]) {
        for (NSString *field in @[WTKeyCapScale, WTLetterKeyCapScale, WTFunctionKeyCapScale, WTSpaceKeyCapScale]) {
            bad[@"settings"] = @{field:invalid};
            WTWriteArchive(bad, legacy);
            WTRequire([WTValidatedSettings(bad[@"settings"])[WTLetterKeyCapScale] isEqual:@100] &&
                      !WTStageBackup(legacy, local, created, NULL, NULL) && !created.count,
                      @"invalid live keycap sizes use default; invalid backups rejected");
        }
    }
    bad[@"settings"] = @{WTKeyCapOverrides:@{@"5":@{@"ini:A":@151}}};
    WTWriteArchive(bad, legacy);
    WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"invalid per-key cap override rejected");
    NSDictionary *grouped = WTValidatedSettings(@{WTLetterKeyCapScale:@121, WTFunctionKeyCapScale:@80, WTSpaceKeyCapScale:@110,
        WTKeyCapOverrides:@{@"5":@{@"ini:A":@137}, @"2":@{@"1:A":@70}}});
    NSArray *liveKeys = @[@"12:A", @"13:B", @"14:DEL", @"15:SPACE", @"16:CHANGE"];
    WTRequire(WTKeyCapScaleForKey(grouped,@"5",@"12:A",liveKeys)==137 && WTKeyCapScaleForKey(grouped,@"5",@"13:B",liveKeys)==121 &&
              WTKeyCapScaleForKey(grouped,@"5",@"14:DEL",liveKeys)==80 && WTKeyCapScaleForKey(grouped,@"5",@"15:SPACE",liveKeys)==110 &&
              WTKeyCapScaleForKey(grouped,@"2",@"1:A",@[@"1:A"])==70, @"physical override precedes group, panels remain independent");
    NSDictionary *resizedKeys = WTKeyCapOverridesEditing(grouped[WTKeyCapOverrides], @"5", liveKeys, @[@"12:A",@"15:SPACE"], @143);
    WTRequire([resizedKeys[@"5"] isEqual:@{@"12:A":@143,@"15:SPACE":@143}] &&
              [resizedKeys[@"2"] isEqual:grouped[WTKeyCapOverrides][@"2"]], @"replace imported aliases, preserve other panels");
    NSDictionary *clearedKeys = WTKeyCapOverridesEditing(resizedKeys, @"5", liveKeys, @[@"12:A",@"15:SPACE"], nil);
    WTRequire(!clearedKeys[@"5"] && [clearedKeys[@"2"] isEqual:resizedKeys[@"2"]], @"clear individual overrides to follow groups");
    NSMutableArray *tooMany = [NSMutableArray new];
    for (NSInteger i = 0; i <= WTSkinLayerLimit; i++) [tooMany addObject:text];
    NSMutableDictionary *invalidLayer = [text mutableCopy];
    invalidLayer[@"size"] = @0;
    for (id layers in @[@{@"5.light":tooMany}, @{@"5.dark":@[invalidLayer]}, @{@"invalid":@[text]},
                        @{@"5.light":@[WTTestLayer(@{@"file":@"../bad.png"})]},
                        @{@"5.light":@[WTTestLayer(sticker)]}, @[]]) {
        bad[@"settings"] = @{WTSkinLayers:layers};
        WTWriteArchive(bad, legacy);
        WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL) && !created.count,
                  @"reject malformed layer groups or missing image payloads");
    }
    for (id invalid in @[@{@"file":@"../a.png", @"mode":@"cover", @"inset":@20, @"opacity":@1},
                          @{@"file":wall[@"file"], @"mode":@"slice", @"inset":@50, @"opacity":@1},
                          @{@"from":@[], @"to":@[], @"angle":@45, @"opacity":@1}, WTTestSurface(wall)]) {
        bad[@"settings"] = @{WTSkinSurfaces:@{@"dark.background":invalid}};
        WTWriteArchive(bad, legacy);
        WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL) && !created.count,
                  @"reject malformed effects and missing image payloads");
    }
    bad[@"settings"] = @{WTKeyAppearance:@{@"5":@{@"ini:A":@{@"radius":@23}}}};
    WTWriteArchive(bad, legacy);
    WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject invalid per-key radius");
    for (NSDictionary *change in @[@{@"duration":@99}, @{@"duration":@501}, @{@"strength":@0},
         @{@"effect":@"unknown"}, @{@"press":@"unknown"}, @{@"press":@"none", @"effect":@"none"},
         @{@"color":@[@0,@0,@0,@2]}, @{@"extra":@1}]) {
        NSMutableDictionary *invalid = [WTTestMotion() mutableCopy];
        [invalid addEntriesFromDictionary:change];
        bad[@"settings"] = @{WTSkinMotion:invalid};
        WTWriteArchive(bad, legacy);
        WTRequire(!WTValidSkinMotion(invalid) && ![WTValidatedSettings(bad[@"settings"])[WTSkinMotion] count] &&
                  !WTStageBackup(legacy, local, created, NULL, NULL) && !created.count,
                  @"ignore malformed live motion, reject malformed archive motion");
    }
    for (id invalid in @[@{@"unknown":@1}, @{@"panel":@0}, @{@"function":@3}, @{@"keys":@"2"}, @[]]) {
        bad[@"settings"] = @{WTSkinGlass:invalid};
        WTWriteArchive(bad, legacy);
        WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject invalid glass");
    }
    for (id invalid in @[@{}, @{@"lines":@{@"size":@0, @"color":@[@0,@0,@0,@1]}},
                             @{@"shade":@{@"size":@3, @"color":@[@1,@1,@1,@1], @"y":@9}},
                             @{@"stroke":@{@"size":@1, @"color":@[@1,@2,@1,@1]}},
                             @{@"light":@{@"size":@101, @"color":@[@1,@1,@1,@1]}}, @{@"other":@1}]) {
        bad[@"settings"] = @{WTSkinMaterials:@{@"dark.background":invalid}};
        WTWriteArchive(bad, legacy);
        WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject malformed material");
    }
    for (id width in @[@0, @129, @"24"]) {
        NSMutableDictionary *tile = [WTTestTile(wall) mutableCopy];
        tile[@"tileWidth"] = width;
        WTRequire(![WTValidatedSettings(@{WTSkinSurfaces:@{@"light.background":tile}})[WTSkinSurfaces] count],
                  @"reject invalid tile width");
    }
    for (NSDictionary *change in @[@{@"density":@2}, @{@"speed":@0}, @{@"strength":@YES}, @{@"flow":@"other"},
                                   @{@"particles":@"other"}, @{@"color":@[@0]}, @{@"path":@"unrelated"}]) {
        NSMutableDictionary *item = [WTTestAmbient()[@"dark"] mutableCopy];
        [item addEntriesFromDictionary:change];
        bad[@"settings"] = @{WTSkinAmbient:@{@"dark":item}};
        WTWriteArchive(bad, legacy);
        WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject malformed dynamic backgrounds");
    }
    for (id groups in @[@{@"delete":font}, @{@"unknown":sound}, @{@"return":@{@"file":@"../x.wav"}}, @[]]) {
        bad[@"settings"] = @{WTAudioGroups:groups};
        WTWriteArchive(bad, legacy);
        WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject malformed click groups");
    }
    for (id invalid in @[@{@"toolbar":@{@"idle":@"yes"}}, @{@"toolbar":@{@"compact":@33}},
                         @{@"panel":@{@"extraTopBandLimit":@YES}}, @{@"panel":@{@"extraTopBandLimit":@17.1}},
                         @{@"panel":@{@"extraTopBandLimit":@(-.1)}}, @{@"panel":@{@"extraTopBandHeight":@48.1}},
                          @{@"panel":@{@"extraTopBandHeight":@YES}}, @{@"panel":@{@"extraTopBandHeight":@12,@"extraTopBandLimit":@0}},
                         @{@"candidate":@{@"spacing":@13}}, @{@"return":@{@"enabled":@2}},
                         @{@"candidate":@{@"hidden":@YES}}, @{@"toolbar":@{@"hidden":@"yes"}},
                         @{@"panel":@{@"inset":@(-1)}}, @{@"candidate":@{@"size":@27}},
                         @{@"toolbar":@{@"darkInk":@[@0,@0,@0,@2]}}, @{@"panel":@{@"border":@YES}},
                         @{@"unknown":@{@"radius":@9}}, @[]]) {
        bad[@"settings"] = @{WTSkinRegions:invalid};
        WTWriteArchive(bad, legacy);
        WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject malformed keyboard regions");
    }
    for (id part in @[@{@"text":@"12345678901234567"}, @{@"text":@"bad\nline"}, @{@"x":@(-1)}, @{@"y":@101},
                     @{@"case":@"other"}, @{@"size":@37}, @{@"font":@"file.ttf"}, @{@"light":@[@0,@1]},
                     @{@"action":@"2:B"}, @{@"hidden":@NO}, @[]]) {
        bad[@"settings"] = @{WTSkinLegends:@{@"5":@{@"ini:A":@{@"main":part}}}};
        WTWriteArchive(bad, legacy);
        WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject invalid legend or action injection");
    }
    bad[@"settings"] = @{WTKeyRemovals:@{@"5":@{@"ini:A":@"space"}}};
    WTWriteArchive(bad, legacy);
    WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject invalid key removal rules");
    bad[@"settings"] = @{WTKeyHitAreas:@{@"5":@{@"1:A":@[@0,@0,@1,@.1]}}};
    WTWriteArchive(bad, legacy);
    WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject invalid touch regions");
    bad[@"settings"] = @{WTIdleToolsVisible:@"no"};
    WTWriteArchive(bad, legacy);
    WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject malformed idle tools switch");
    for (id malformed in @[@42, @"", @"arbitrarySelector:", @"toolbar.-12", @"toolbar.1x", @"control."]) {
        bad[@"settings"] = @{WTIdleToolsTapAction:malformed};
        WTWriteArchive(bad, legacy);
        WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject invalid shortcut mapping");
    }
    WTRequire([WTIdleShortcutAction(@{WTIdleToolsTapAction:@"voice", WTIdleToolsSwipeAction:@"none"}, NO) isEqual:@"voice"] &&
              [WTIdleShortcutAction(@{WTIdleToolsTapAction:@"voice", WTIdleToolsSwipeAction:@"none"}, YES) isEqual:@"none"] &&
              [WTIdleShortcutSymbol(@{WTIdleToolsTapAction:@"voice"}) isEqual:@"mic"] &&
              [WTIdleShortcutSymbol(@{WTIdleToolsTapAction:@"voice", WTIdleToolsFollowIcon:@NO}) isEqual:@"square.grid.2x2"],
              @"mappings are independent and icon mode follows tap only");
    WTRequire(WTValidIdleShortcutAction(@"toolbar.23") && WTValidIdleShortcutAction(@"control.设置") &&
              WTValidIdleShortcutAction(@"translation") && !WTValidIdleShortcutAction(@"control.\n"),
              @"native observed action IDs are data only");
    bad[@"settings"] = @{WTExpandClipboard:@"yes"};
    WTWriteArchive(bad, legacy);
    WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject invalid clipboard toggle");
    WTRequire(!WTValidatedSettings(@{})[@"elementMetrics"][@"idleTools.iconSize"], @"legacy uses default tools glyph size");
    WTRequire(WTValidIdleToolsMetrics(@{@"idleTools.iconSize":@19}) &&
              WTValidIdleToolsMetrics(@{@"idleTools.shiftX":@(-12), @"idleTools.shiftY":@12}),
              @"old tools settings and offset boundaries");
    for (id delta in @[@(-13), @13, @"2"]) {
        NSDictionary *invalid = @{@"elementMetrics":@{@"idleTools.shiftX":delta, @"idleTools.shiftY":@(-1)}};
        WTRequire([WTValidatedSettings(invalid)[@"elementMetrics"] isEqual:@{@"idleTools.shiftY":@(-1)}] &&
                  !WTValidIdleToolsMetrics(@{@"idleTools.shiftY":delta}), @"validate each position independently");
        bad[@"settings"] = invalid;
        WTWriteArchive(bad, legacy);
        WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject invalid idle icon offset");
    }
    for (id size in @[@7, @37, @"24"]) {
        NSDictionary *invalid = @{@"elementMetrics":@{@"idleTools.iconSize":size, @"emoji.iconSize":@20}};
        WTRequire([WTValidatedSettings(invalid)[@"elementMetrics"] isEqual:@{@"emoji.iconSize":@20}], @"discard only bad size");
        bad[@"settings"] = invalid;
        WTWriteArchive(bad, legacy);
        WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject bad tools icon size");
    }
    bad[@"settings"] = @{WTIconAssets:@{@"emoji":icon}};
    WTWriteArchive(bad, legacy);
    error = nil;
    WTRequire(!WTStageBackup(legacy, local, created, NULL, &error) && error && !created.count, @"reject missing asset payload");
    WTRequire(!WTCommitBackupRestore(nil, created, ^BOOL(__unused NSDictionary *values) {
        WTRequire(NO, @"invalid backup must not reach application save");
        return NO;
    }), @"invalid backup is rejected before saving");
}

static void WTTestPrivateBackup(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *parent = WTTestRoot;
    NSURL *vault = [parent URLByAppendingPathComponent:@"Private" isDirectory:YES];
    WTTestRoot = [parent URLByAppendingPathComponent:@"Primary" isDirectory:YES];
    NSURL *theme = [WTTestRoot URLByAppendingPathComponent:@"WeTypeTheme-v1.plist"];
    NSURL *user = [WTTestRoot URLByAppendingPathComponent:@"Users/00000000000000000000000000000000" isDirectory:YES];
    NSURL *second = [WTTestRoot URLByAppendingPathComponent:@"Users/abcdabcdabcdabcdabcdabcdabcdabcd" isDirectory:YES];
    NSURL *file = [user URLByAppendingPathComponent:@"settings"];
    NSURL *other = [second URLByAppendingPathComponent:@"settings"];
    for (NSURL *folder in @[user, second, WTAssetDirectory()])
        WTRequire([fm createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:NULL], @"test setup");
    NSData *original = [@"mine" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *fresh = [@"auto" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *edited = [@"edit" dataUsingEncoding:NSUTF8StringEncoding];
    WTRequire([original writeToURL:file atomically:YES] && [edited writeToURL:other atomically:YES], @"per-user files");
    NSDictionary *font = WTMakeAsset(@"ttf", @"caption");
    NSDictionary *sound = WTMakeAsset(@"caf", @"sound");
    NSDictionary *icon = WTMakeAsset(@"png", @"icon");
    NSMutableDictionary *values = [WTDefaults() mutableCopy];
    values[WTEnabled] = @YES;
    values[WTRevision] = NSUUID.UUID.UUIDString;
    values[WTLogoKey] = @{WTCaptionFontFile:font[@"file"]};
    values[WTAudioLibrary] = @[sound];
    values[WTIconAssets] = @{@"emoji":icon};
    NSDictionary *wall = WTMakeAsset(@"png", @"private skin");
    values[WTSkinSurfaces] = @{@"dark.background":WTTestSurface(wall)};
    NSDictionary *decal = WTMakeAsset(@"png", @"private layer");
    values[WTSkinLayers] = @{@"1.dark":@[WTTestLayer(decal), WTTestLayer(nil)]};
    WTWriteArchive(values, theme);
    WTRequire(WTReconcilePrivateBackup(WTTestRoot, vault) == 0, @"seed a complete snapshot");
    WTRequire([fm removeItemAtURL:WTAssetURL(icon) error:NULL] &&
              (WTReconcilePrivateBackup(WTTestRoot, vault) & WTRecoveredTheme), @"repair an individual asset");
    WTRequire([fm moveItemAtURL:WTTestRoot toURL:[parent URLByAppendingPathComponent:@"old"] error:NULL] &&
              [fm createDirectoryAtURL:user withIntermediateDirectories:YES attributes:nil error:NULL], @"new root");
    [fresh writeToURL:file atomically:YES];
    WTMarkKeyboardBootstrap(file);
    WTRequire(WTMatchesKeyboardBootstrap(file), @"recognize the first keyboard write");
    WTRequire(WTReconcilePrivateBackup(WTTestRoot, vault) == (WTRecoveredNative | WTRecoveredTheme),
              @"repair after keyboard-first recreation");
    WTRequire([[NSData dataWithContentsOfURL:file] isEqual:original] &&
              [[NSData dataWithContentsOfURL:other] isEqual:edited], @"keep accounts separate regardless of file size");
    WTRequire([[NSDictionary dictionaryWithContentsOfURL:theme error:NULL] isEqual:values], @"restore exact revision");
    for (NSDictionary *asset in @[font, sound, icon, wall, decal])
        WTRequire([[NSData dataWithContentsOfURL:WTAssetURL(asset)] isEqual:[asset[@"name"] dataUsingEncoding:NSUTF8StringEncoding]],
                  @"restore referenced asset bytes");
    WTRequire(WTReconcilePrivateBackup(WTTestRoot, vault) == 0, @"subsequent pass is idempotent");
    WTWriteArchive(WTDefaults(), theme);
    WTRequire(WTReconcilePrivateBackup(WTTestRoot, vault) & WTBackupDeferred, @"do not back up unversioned defaults");
    WTRequire([fm moveItemAtURL:WTTestRoot toURL:[parent URLByAppendingPathComponent:@"old2"] error:NULL] &&
              [fm createDirectoryAtURL:user withIntermediateDirectories:YES attributes:nil error:NULL], @"third root");
    [fresh writeToURL:file atomically:YES];
    WTMarkKeyboardBootstrap(file);
    [edited writeToURL:file atomically:YES];
    WTRequire(!WTMatchesKeyboardBootstrap(file), @"later user edit invalidates the marker");
    WTReconcilePrivateBackup(WTTestRoot, vault);
    WTRequire([[NSData dataWithContentsOfURL:file] isEqual:edited], @"never replace later edits");
    WTRequire([[NSDictionary dictionaryWithContentsOfURL:theme error:NULL] isEqual:values], @"last good theme survives");
    [NSData.data writeToURL:file atomically:YES];
    WTRequire(WTReconcilePrivateBackup(WTTestRoot, vault) & WTBackupDeferred, @"empty native save is not a valid snapshot");
    [fm removeItemAtURL:file error:NULL];
    WTRequire((WTReconcilePrivateBackup(WTTestRoot, vault) & WTRecoveredNative) &&
              [[NSData dataWithContentsOfURL:file] isEqual:edited], @"missing file restored from latest successful save");
    values[WTRevision] = NSUUID.UUID.UUIDString;
    values[WTFontAsset] = @{@"file":[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"otf"]};
    WTWriteArchive(values, theme);
    WTRequire(WTReconcilePrivateBackup(WTTestRoot, vault) & WTBackupDeferred, @"incomplete assets cannot replace good snapshot");
    [fm removeItemAtURL:theme error:NULL];
    WTRequire((WTReconcilePrivateBackup(WTTestRoot, vault) & WTRecoveredTheme) &&
              ![[NSDictionary dictionaryWithContentsOfURL:theme error:NULL][WTRevision] isEqual:values[WTRevision]],
              @"keep prior complete revision");
    WTTestRoot = parent;
}

static void WTTestSkinLibrary(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *dir = [WTTestRoot URLByAppendingPathComponent:@"Skins" isDirectory:YES];
    WTRequire([fm createDirectoryAtURL:dir withIntermediateDirectories:NO attributes:nil error:NULL], @"create test library");
    NSMutableDictionary *current = [WTDefaults() mutableCopy];
    current[WTKeyAppearance] = @{@"5":@{@"1:A":@{@"action":@"2:B", @"caption":@"B", @"radius":@7}}};
    current[WTExpandClipboard] = @YES;
    current[WTKeyReplacementText] = @{@"5":@{@"2:B":@"!"}};
    current[WTKeyLayouts] = @{@"5":@{@"1:A":@[@.1,@.1,@.2,@.3]}};
    current[WTKeyHitAreas] = @{@"5":@{@"1:A":@[@.1,@.05,@.8,@.9]}};
    current[WTFontLibrary] = @[WTMakeAsset(@"ttf", @"keep font")];
    current[WTAudioAsset] = WTMakeAsset(@"caf", @"keep sound");
    current[WTIconAssets] = @{@"emoji":WTMakeAsset(@"png", @"keep icon")};
    current[WTRevision] = NSUUID.UUID.UUIDString;
    WTRequire(![WTSkinDocument createAt:dir name:@"  " settings:current error:NULL], @"reject empty name");
    WTSkinDocument *doc = [WTSkinDocument createAt:dir name:@"First" settings:current error:NULL];
    WTRequire(doc && !doc.style[WTExpandClipboard] && !doc.style[WTRevision] && !doc.style[WTIconAssets] &&
              !doc.style[WTKeyAppearance][@"5"][@"1:A"][@"action"], @"keep preferences, actions and assets local");
    NSMutableDictionary *legacyStyle = [doc.style mutableCopy];
    for (NSString *field in @[WTLetterKeyCapScale, WTFunctionKeyCapScale, WTSpaceKeyCapScale, WTKeyCapOverrides]) [legacyStyle removeObjectForKey:field];
    legacyStyle[WTKeyCapScale] = @85;
    [legacyStyle removeObjectForKey:WTSkinSurfaces];
    [legacyStyle removeObjectForKey:WTSkinLayers];
    [legacyStyle removeObjectForKey:WTSkinMotion];
    [legacyStyle removeObjectForKey:WTSkinGlass];
    [legacyStyle removeObjectForKey:WTSkinMaterials];
    [legacyStyle removeObjectForKey:WTSkinAmbient];
    [legacyStyle removeObjectForKey:WTSkinRegions];
    [legacyStyle removeObjectForKey:WTSkinLegends];
    [legacyStyle removeObjectForKey:WTSkinParts];
    NSURL *oldDraft = [dir URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"plist"]];
    WTWriteArchive(@{@"format":@1, @"name":@"Old", @"date":NSDate.date, @"style":legacyStyle}, oldDraft);
    NSArray<WTSkinDocument *> *drafts = [WTSkinDocument documentsAt:dir error:NULL];
    WTSkinDocument *old = [drafts.firstObject.name isEqual:@"Old"] ? drafts.firstObject : drafts.lastObject;
    WTRequire(drafts.count == 2 && [old.name isEqual:@"Old"] && [old.style[WTLetterKeyCapScale] isEqual:@85] &&
              [old.style[WTFunctionKeyCapScale] isEqual:@85] && [old.style[WTSpaceKeyCapScale] isEqual:@85] &&
              [old.style[WTSkinSurfaces] isEqual:@{}] &&
              [old.style[WTSkinAmbient] isEqual:@{}] && [old.style[WTSkinRegions] isEqual:@{}] && [old.style[WTSkinLayers] isEqual:@{}] && [old.style[WTSkinLegends] isEqual:@{}] && [old.style[WTSkinMaterials] isEqual:@{}] && [old.style[WTSkinMotion] isEqual:@{}] &&
              [fm removeItemAtURL:oldDraft error:NULL], @"upgrade plain drafts without rewriting them");
    NSDictionary *original = doc.style;
    NSArray *keys = @[@"1:A", @"2:B"];
    NSArray *pink = @[@1, @0.6, @0.7, @0];
    NSDictionary *batch = WTSkinEdit(original, @"5", keys, @{}, NO, @"fill", pink);
    batch = WTSkinEdit(batch, @"5", keys, @{}, YES, @"pressed", pink);
    batch = WTSkinEdit(batch, @"5", keys, @{}, NO, @"radius", @0);
    batch = WTSkinEdit(batch, @"5", keys, @{}, NO, @"shadow", @{@"opacity":@0});
    NSDictionary *image = WTMakeAsset(@"png", @"draft keyboard");
    batch = WTSkinEdit(batch, @"5", keys, @{}, YES, @"surface.pressed", WTTestSurface(image));
    batch = WTSkinEdit(batch, @"5", keys, @{@"1:A":@"3:C"}, NO, @"legends", WTTestLegend());
    WTRequire([batch[WTSkinLegends][@"5"][@"1:A"] isEqual:WTTestLegend()] &&
              [batch[WTSkinLegends][@"5"][@"2:B"] isEqual:WTTestLegend()] &&
              !batch[WTSkinLegends][@"5"][@"3:C"], @"legend does not follow a swapped color source");
    batch = WTSkinEdit(batch, @"5", keys, @{}, NO, @"material.fill", WTTestMaterial());
    batch = WTSkinEdit(batch, @"5", @[], @{}, YES, @"material.background", WTTestMaterial());
    NSDictionary *cleared = WTSkinEdit(batch, @"5", @[@"1:A"], @{}, NO, @"material.fill", nil);
    WTRequire([batch[WTSkinMaterials] count] == 3 && [cleared[WTSkinMaterials] count] == 2 &&
              [cleared[WTSkinMaterials][@"key.5.2:B.light.fill"] isEqual:WTTestMaterial()] &&
              [cleared[WTSkinMaterials][@"dark.background"] isEqual:WTTestMaterial()] &&
              [cleared[WTSkinSurfaces] isEqual:batch[WTSkinSurfaces]], @"changing a material preserves artwork and siblings");
    NSMutableDictionary *resized = [batch mutableCopy];
    resized[WTLetterKeyCapScale] = @127;
    resized[WTFunctionKeyCapScale] = @83;
    resized[WTSpaceKeyCapScale] = @140;
    resized[WTKeyCapOverrides] = @{@"5":@{@"1:A":@115}};
    batch = [resized copy];
    WTRequire([doc edit:batch error:NULL] && doc.canUndo && !doc.canRedo && [doc.style[WTLetterKeyCapScale] isEqual:@127] &&
              [doc.style[WTKeyCapOverrides][@"5"][@"1:A"] isEqual:@115],
              @"one transaction for grouped skin updates including keycap size");
    for (NSString *key in keys) {
        NSDictionary *colors = doc.style[WTCustomColors];
        WTRequire([colors[WTIndividualKeyColorKey(@"5", key, NO, @"fill")] isEqual:pink] &&
                  [colors[WTIndividualKeyColorKey(@"5", key, YES, @"pressed")] isEqual:pink] &&
                  !colors[WTIndividualKeyColorKey(@"5", key, YES, @"fill")], @"isolate press and dark states");
    }
    WTRequire([doc undo:NULL] && [doc.style isEqual:original] && [doc.style[WTLetterKeyCapScale] isEqual:@100] && ![doc.style[WTKeyCapOverrides] count] &&
              !doc.canUndo && doc.canRedo, @"undo whole group restores original cap size");
    WTRequire([doc redo:NULL] && [doc.style isEqual:batch] && [doc.style[WTLetterKeyCapScale] isEqual:@127] && [doc.style[WTKeyCapOverrides][@"5"][@"1:A"] isEqual:@115], @"redo restores batch");
    WTSkinDocument *reopened = [WTSkinDocument documentsAt:dir error:NULL].firstObject;
    WTRequire([reopened.style isEqual:doc.style], @"reopen autosaved draft");
    WTRequire([fm removeItemAtURL:WTAssetURL(image) error:NULL], @"simulate lost draft image in shared storage");
    BOOL (^rejectSave)(NSDictionary *) = ^BOOL(__unused NSDictionary *settings) { return NO; };
    WTRequire(![reopened applyToSettings:current save:rejectSave error:NULL] &&
              ![fm fileExistsAtPath:WTAssetURL(image).path], @"rollback unpublished image when saving fails");
    WTRequire(![reopened applyToSettings:batch save:rejectSave error:NULL] &&
              [fm fileExistsAtPath:WTAssetURL(image).path], @"retain repaired image for active skin");
    WTRequire([fm removeItemAtURL:WTAssetURL(image) error:NULL] &&
              [reopened applyToSettings:current save:^BOOL(NSDictionary *settings) {
                  return [settings[WTSkinSurfaces] count] == 2 &&
                    [[NSData dataWithContentsOfURL:WTAssetURL(image)] isEqual:[@"draft keyboard" dataUsingEncoding:NSUTF8StringEncoding]];
              } error:NULL], @"republish private image before committing new settings");
    NSDictionary *merged = WTSkinMergedSettings(current, doc.style);
    WTRequire([merged[WTKeyAppearance][@"5"][@"1:A"][@"action"] isEqual:@"2:B"] &&
              [merged[WTKeyAppearance][@"5"][@"1:A"][@"radius"] isEqual:@0] &&
              [current[WTKeyAppearance][@"5"][@"1:A"][@"radius"] isEqual:@7], @"merge without editing live settings");
    WTRequire([merged[WTLetterKeyCapScale] isEqual:@127] && [current[WTLetterKeyCapScale] isEqual:@100],
              @"applying a resized skin does not change the source configuration");
    for (NSString *key in @[WTKeyLayouts, WTKeyHitAreas, WTKeyReplacementText, WTFontLibrary, WTAudioAsset, WTIconAssets, WTExpandClipboard, WTRevision])
        WTRequire([merged[key] isEqual:current[key]], @"preserve unrelated settings");
    WTSkinDocument *copy = [WTSkinDocument createAt:dir name:@"Copy" settings:doc.style error:NULL];
    WTRequire([copy rename:@"Second" error:NULL] && [copy.name isEqual:@"Second"], @"rename copy");
    WTRequire([doc undo:NULL] && [doc edit:WTSkinEdit(doc.style, @"5", @[], @{}, NO, @"background", pink) error:NULL] &&
              !doc.canRedo && [copy.style isEqual:batch], @"fork history without modifying copy");
    WTRequire([copy remove:NULL] && [WTSkinDocument documentsAt:dir error:NULL].count == 1, @"delete one draft");
    NSDictionary *offline = WTSkinEdit(WTSkinStyle(WTDefaults()), @"5", @[@"ini:A"], @{}, NO, @"radius", @12);
    WTRequire([WTKeyRadiusOverride(offline[WTKeyAppearance][@"5"], @"1:KEY_A") isEqual:@12], @"resource to native radius");
    offline = WTSkinEdit(offline, @"5", @[@"1:KEY_A"], @{}, NO, @"radius", nil);
    WTRequire(![offline[WTKeyAppearance] count], @"restore inherited radius");
    NSDictionary *swapped = WTSkinEdit(offline, @"5", @[@"1:A"], @{@"1:A":@"2:B"}, NO, @"tint", pink);
    WTRequire([swapped[WTCustomColors][@"key.5.2:B.light.tint"] isEqual:pink], @"honor swapped color source");
    NSDictionary *decal = WTMakeAsset(@"png", @"layer only");
    NSString *light = WTLayerSlot(@"5", NO), *dark = WTLayerSlot(@"5", YES);
    NSArray *initial = @[WTTestLayer(nil), WTTestLayer(decal)];
    NSArray *reordered = @[initial[1], initial[0]];
    WTRequire([doc setLayers:initial forSlot:light error:NULL] && [doc setLayers:reordered forSlot:light error:NULL] &&
              [doc undo:NULL] && [doc.style[WTSkinLayers][light] isEqual:initial] &&
              [doc redo:NULL] && [doc.style[WTSkinLayers][light] isEqual:reordered], @"restore stacking order");
    WTRequire([doc setLayers:initial forSlot:dark error:NULL] && [doc setLayers:@[] forSlot:light error:NULL] &&
              !doc.style[WTSkinLayers][light] && [doc.style[WTSkinLayers][dark] isEqual:initial],
              @"remove the last layer without affecting the other appearance");
    WTRequire([fm removeItemAtURL:WTAssetURL(decal) error:NULL] &&
              ![doc applyToSettings:current save:rejectSave error:NULL] &&
              ![fm fileExistsAtPath:WTAssetURL(decal).path] &&
              ![doc applyToSettings:doc.style save:rejectSave error:NULL] &&
              [[NSData dataWithContentsOfURL:WTAssetURL(decal)] isEqual:[@"layer only" dataUsingEncoding:NSUTF8StringEncoding]],
              @"preserve repairs of live layer images and roll back unpublished copies");
    NSDictionary *before = doc.style;
    WTRequire(![doc edit:WTSkinEdit(before, @"5", keys, @{}, NO, @"radius", @99) error:NULL], @"reject invalid style");
    WTRequire([fm moveItemAtURL:dir toURL:[WTTestRoot URLByAppendingPathComponent:@"Offline"] error:NULL], @"simulate unavailable directory");
    WTRequire(![doc setLayers:reordered forSlot:dark error:NULL] &&
              ![doc edit:batch error:NULL] && ![doc undo:NULL] && [doc.style isEqual:before] && doc.canUndo,
              @"failed writes keep history and draft intact");
}

static void WTTestSkinExchange(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *library = [WTTestRoot URLByAppendingPathComponent:@"Share" isDirectory:YES];
    WTRequire([fm createDirectoryAtURL:library withIntermediateDirectories:YES attributes:nil error:NULL], @"skin library");
    NSData *png = [[NSData alloc] initWithBase64EncodedString:
        @"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGMwdgn9DwADRgHM73L1cQAAAABJRU5ErkJggg==" options:0];
    NSDictionary *image = WTMakeAsset(@"png", @"sticker");
    WTRequire([png writeToURL:WTAssetURL(image) atomically:YES], @"real PNG fixture");
    NSMutableDictionary *settings = [WTDefaults() mutableCopy];
    settings[WTRevision] = NSUUID.UUID.UUIDString;
    settings[WTExpandClipboard] = @YES;
    settings[WTSkinMotion] = WTTestMotion();
    settings[WTSkinGlass] = @{@"panel":@2};
    settings[WTLetterKeyCapScale] = @129;
    settings[WTFunctionKeyCapScale] = @88;
    settings[WTSpaceKeyCapScale] = @144;
    settings[WTKeyCapOverrides] = @{@"5":@{@"12:[KEY_A]":@136, @"11:X":@72, @"12:X":@123}};
    settings[WTFontAsset] = WTMakeAsset(@"ttf", @"local font");
    settings[WTAudioAsset] = WTMakeAsset(@"wav", @"local sound");
    settings[WTIconAssets] = @{@"emoji":WTMakeAsset(@"png", @"local icon")};
    settings[WTKeyReplacementText] = @{@"5":@{@"1:A":@"private"}};
    settings[WTKeyAppearance] = @{@"5":@{@"12:[KEY_A]":@{@"radius":@8, @"shadow":@{@"opacity":@.7},
        @"action":@"2:B", @"caption":@"private"}, @"11:X":@{@"radius":@4}, @"12:X":@{@"radius":@5}}};
    NSArray *ink = @[@1,@0,@0,@1];
    settings[WTCustomColors] = @{@"key.5.12:[KEY_A].light.tint":ink, @"key.5.6:[KEY_.].dark.fill":ink};
    settings[WTSkinSurfaces] = @{@"key.5.12:[KEY_A].dark.pressed":WTTestTile(image)};
    settings[WTSkinMaterials] = @{@"key.5.12:[KEY_A].dark.pressed":WTTestMaterial()};
    settings[WTSkinAmbient] = WTTestAmbient();
    settings[WTSkinRegions] = WTTestRegions();
    settings[WTSkinLegends] = @{@"5":@{@"12:[KEY_A]":WTTestLegend(), @"11:X":@{@"main":@{@"text":@"X1"}},
                                       @"12:X":@{@"main":@{@"text":@"X2"}}}};
    settings[WTSkinLayers] = @{@"1.dark":@[WTTestLayer(nil), WTTestLayer(image), WTTestLayer(image)]};
    NSError *error = nil;
    WTSkinDocument *source = [WTSkinDocument createAt:library name:@"Test / Skin" settings:settings error:&error];
    WTRequire(source && [fm removeItemAtURL:WTAssetURL(image) error:NULL], @"draft retains its own copy");
    NSURL *file = WTExportSkin(source, &error);
    WTRequire(file && !error && [file.pathExtension isEqual:@"wttskin"] &&
              [file.lastPathComponent isEqual:@"Test _ Skin.wttskin"], @"portable filename");
    NSDictionary *archive = [NSDictionary dictionaryWithContentsOfURL:file error:&error];
    NSMutableDictionary *style = [archive[@"style"] mutableCopy];
    WTRequire(!style[WTSkinParts], @"no opt-in components in a plain package");
    style[WTSkinParts] = @{};
    WTRequire([archive[@"files"] count] == 1 && [archive[@"files"][image[@"file"]] isEqual:png] &&
              [style isEqual:source.style] && !style[WTKeyAppearance][@"5"][@"12:[KEY_A]"][@"action"] &&
              !style[WTKeyAppearance][@"5"][@"12:[KEY_A]"][@"caption"], @"deduplicate art and exclude actions");
    for (NSString *field in @[WTFontAsset, WTAudioAsset, WTIconAssets, WTKeyReplacementText, WTRevision, WTExpandClipboard])
        WTRequire(!style[field], @"no unrelated settings in the skin package");

    WTSkinDocument *copy = WTImportSkin(file, library, &error);
    WTRequire(copy && !error && [copy.style[WTSkinGlass] isEqual:settings[WTSkinGlass]] && [copy.style[WTSkinMotion] isEqual:WTTestMotion()] && [copy.name isEqual:@"Test / Skin (2)"] &&
              [WTSkinDocument documentsAt:library error:NULL].count == 2, @"import as a new draft");
    WTRequire([copy.style[WTSkinAmbient] isEqual:WTTestAmbient()], @"dynamic background round trip");
    WTRequire([copy.style[WTLetterKeyCapScale] isEqual:@129] &&
              [WTSkinMergedSettings(WTDefaults(), copy.style)[WTSpaceKeyCapScale] isEqual:@144] &&
              [copy.style[WTKeyCapOverrides][@"5"][@"ini:A"] isEqual:@136] &&
              [copy.style[WTKeyCapOverrides][@"5"][@"11:X"] isEqual:@72] &&
              [copy.style[WTKeyCapOverrides][@"5"][@"12:X"] isEqual:@123], @"portable keycap size and unique aliases round trip");
    WTRequire([copy.style[WTSkinRegions] isEqual:WTTestVisualRegions()] &&
              [WTSkinMergedSettings(WTDefaults(), copy.style)[WTSkinRegions] isEqual:WTTestVisualRegions()] &&
              !style[WTSkinRegions][@"panel"][@"extraTopBandLimit"] && !style[WTSkinRegions][@"toolbar"][@"idle"],
              @"portable bar/panel appearance omits local top gap and idle behavior");
    NSMutableDictionary *plainBars = [copy.style mutableCopy];
    plainBars[WTSkinRegions] = @{};
    WTRequire([copy edit:plainBars error:NULL] && [copy.style[WTSkinRegions] isEqual:@{}] &&
              [copy undo:NULL] && [copy.style[WTSkinRegions] isEqual:WTTestVisualRegions()] &&
              [copy redo:NULL] && [copy.style[WTSkinRegions] isEqual:@{}] && [copy undo:NULL],
              @"clearing and restoring region overrides does not discard artwork");
    NSDictionary *legends = copy.style[WTSkinLegends][@"5"];
    WTRequire([legends[WTLegendStorageKey(legends, @"73:A")] isEqual:WTTestLegend()] &&
              [legends[@"11:X"][@"main"][@"text"] isEqual:@"X1"] && [legends[@"12:X"][@"main"][@"text"] isEqual:@"X2"],
              @"match unique legends and preserve duplicate physical keys");
    NSDictionary *reset = WTSkinEdit(copy.style, @"5", @[@"73:A"], nil, YES, @"legends", nil);
    WTRequire(!reset[WTSkinLegends][@"5"][@"ini:A"] && [reset[WTSkinLegends][@"5"] count] == 2,
              @"clear inherited lettering without disturbing other keys");
    NSDictionary *keys = copy.style[WTKeyAppearance][@"5"];
    NSDictionary *surfaces = copy.style[WTSkinSurfaces], *colors = copy.style[WTCustomColors];
    WTRequire([WTKeyRadiusOverride(keys, @"73:KEY_A") isEqual:@8] &&
              [keys[WTKeyShadowStorageKey(keys, @"73:KEY_A")][@"shadow"][@"opacity"] isEqual:@.7] &&
              [keys[@"11:X"][@"radius"] isEqual:@4] && [keys[@"12:X"][@"radius"] isEqual:@5] &&
              [colors[WTResolvedKeyColorKey(colors, @"5", @"73:A", NO, @"tint")] isEqual:ink] &&
              [colors[@"key.5.ini:..dark.fill"] isEqual:ink], @"adapt tag changes, punctuation and ambiguous names");
    NSDictionary *cap = surfaces[WTResolvedKeyColorKey(surfaces, @"5", @"73:A", YES, @"pressed")];
    WTRequire([copy.style[WTSkinMaterials][@"key.5.ini:A.dark.pressed"] isEqual:WTTestMaterial()] &&
              [cap[@"mode"] isEqual:@"tile"] && [cap[@"tileWidth"] isEqual:@12], @"portable material and pattern");
    NSString *filename = cap[@"file"];
    NSArray *layers = copy.style[WTSkinLayers][@"1.dark"];
    WTRequire(filename && ![filename isEqual:image[@"file"]] && [layers[0] isEqual:WTTestLayer(nil)] &&
              [layers[1][@"file"] isEqual:filename] && [layers[2][@"file"] isEqual:filename] &&
              [[NSData dataWithContentsOfURL:[copy.imageDirectory URLByAppendingPathComponent:filename]] isEqual:png] &&
              ![fm fileExistsAtPath:WTAssetURL(cap).path], @"one new private PNG, no live changes");
    WTRequire([copy applyToSettings:settings save:^BOOL(NSDictionary *values) {
        return [values[WTKeyAppearance][@"5"][@"12:[KEY_A]"][@"action"] isEqual:@"2:B"] &&
               [values[WTFontAsset] isEqual:settings[WTFontAsset]] && [values[WTAudioAsset] isEqual:settings[WTAudioAsset]] &&
               [[NSData dataWithContentsOfURL:WTAssetURL(cap)] isEqual:png];
    } error:NULL], @"apply after review, preserving local data");

    NSURL *roundTrip = WTExportSkin(copy, &error);
    NSURL *secondLibrary = [WTTestRoot URLByAppendingPathComponent:@"DeviceTwo" isDirectory:YES];
    WTSkinDocument *second = WTImportSkin(roundTrip, secondLibrary, &error);
    WTRequire(second && !error && [second.style[WTLetterKeyCapScale] isEqual:@129] && [second.style[WTKeyCapOverrides] isEqual:copy.style[WTKeyCapOverrides]] && [second.style[WTCustomColors] isEqual:colors] &&
              [second.style[WTKeyAppearance][@"5"] isEqual:keys] &&
              ![WTLayerImageNames(second.style) containsObject:filename], @"portable identifiers survive repeat sharing");
    [fm removeItemAtURL:roundTrip.URLByDeletingLastPathComponent error:NULL];
    NSURL *invalid = [WTTestRoot URLByAppendingPathComponent:@"Invalid.wttskin"];
    NSMutableDictionary *injected = [style mutableCopy];
    injected[WTKeyReplacementText] = settings[WTKeyReplacementText];
    NSMutableDictionary *badRegions = [style mutableCopy];
    badRegions[WTSkinRegions] = @{@"candidate":@{@"hidden":@YES}};
    NSMutableDictionary *badLegend = [style mutableCopy];
    badLegend[WTSkinLegends] = @{@"5":@{@"ini:A":@{@"main":@{@"action":@"2:B"}}}};
    NSMutableDictionary *badMotion = [style mutableCopy];
    badMotion[WTSkinMotion] = @{@"duration":@1000};
    NSMutableDictionary *badScale = [style mutableCopy];
    badScale[WTLetterKeyCapScale] = @151;
    for (NSDictionary *change in @[@{@"style":badScale}, @{@"style":badRegions}, @{@"style":badLegend}, @{@"style":badMotion}, @{@"schema":@2}, @{@"format":@"WeTypeThemeConfiguration"},
         @{@"style":injected}, @{@"files":@{}}, @{@"files":@{@"../outside.png":png}},
         @{@"files":@{image[@"file"]:[@"bad png" dataUsingEncoding:NSUTF8StringEncoding]}}]) {
        NSMutableDictionary *bad = [archive mutableCopy];
        [bad addEntriesFromDictionary:change];
        WTWriteArchive(bad, invalid);
        error = nil;
        @autoreleasepool {
            WTRequire(!WTImportSkin(invalid, library, &error), @"invalid package rejected");
        }
        WTRequire([error.domain isEqual:@"WeTypeTheme.SkinArchive"] && error.localizedDescription.length,
                  @"invalid package error remains valid after autorelease pool drained");
    }
    WTRequire([WTSkinDocument documentsAt:library error:NULL].count == 2 &&
              [fm contentsOfDirectoryAtPath:copy.imageDirectory.path error:NULL].count == 2,
              @"failed imports leave no drafts or temporary images");
    NSURL *blocked = [WTTestRoot URLByAppendingPathComponent:@"Blocked" isDirectory:YES];
    WTRequire([fm createDirectoryAtURL:blocked withIntermediateDirectories:NO attributes:nil error:NULL] &&
              [png writeToURL:[blocked URLByAppendingPathComponent:@"Images"] atomically:YES] &&
              !WTImportSkin(file, blocked, NULL) && ![WTSkinDocument documentsAt:blocked error:NULL].count,
              @"unwritable import destination publishes no draft");
    NSURL *missingArtwork = [copy.imageDirectory URLByAppendingPathComponent:filename];
    WTRequire([fm removeItemAtURL:missingArtwork error:NULL], @"remove artwork fixture");
    NSError *missingError = nil;
    @autoreleasepool {
        WTRequire(!WTExportSkin(copy, &missingError), @"never export incomplete artwork");
    }
    WTRequire(missingError.domain.length && missingError.localizedDescription.length,
              @"missing artwork error remains valid after autorelease pool drained");
    WTRequire([[@"bad png" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:missingArtwork atomically:YES],
              @"write invalid artwork fixture");
    NSError *badArtworkError = nil;
    @autoreleasepool {
        WTRequire(!WTExportSkin(copy, &badArtworkError), @"never export corrupt artwork");
    }
    WTRequire([badArtworkError.domain isEqual:@"WeTypeTheme.SkinArchive"] && badArtworkError.localizedDescription.length,
              @"corrupt artwork error remains valid after autorelease pool drained");
    [fm removeItemAtURL:file.URLByDeletingLastPathComponent error:NULL];
}

static void WTTestLocalSkinBehavior(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *dir = [WTTestRoot URLByAppendingPathComponent:@"LocalSkinBehavior" isDirectory:YES];
    WTRequire([fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:NULL], @"local behavior test directory");
    WTRequire(WTValidTopGapLimit(@0) && WTValidTopGapLimit(@17) && WTValidTopGapLimit(@8.5) && !WTValidTopGapLimit(@YES) &&
              !WTValidTopGapLimit(@17.1) && !WTValidTopGapLimit(@"0") && !WTValidTopGapLimit(@(-.1)), @"decimal top gap validation");

    NSMutableDictionary *live = [WTDefaults() mutableCopy];
    live[WTSkinRegions] = WTTestRegions();
    NSDictionary *oldStyleLocal = WTTestRegions();
    NSMutableDictionary *legacyStyle = [WTSkinStyle(live) mutableCopy];
    legacyStyle[WTSkinRegions] = oldStyleLocal; // Schema-1 0.5.4 draft and exchange format.
    WTRequire(!WTSkinStyleIsValid(legacyStyle), @"new draft writer refuses device behavior in portable style");
    NSMutableDictionary *styleMigration = [legacyStyle mutableCopy];
    WTRequire(WTMigrateSkinRegionStyle(styleMigration) && [styleMigration[WTSkinRegions] isEqual:WTTestVisualRegions()],
              @"load old 0.5.4 cap and idle safely as visuals only");
    NSMutableDictionary *badStyle = [legacyStyle mutableCopy];
    badStyle[WTSkinRegions] = @{@"panel":@{@"extraTopBandLimit":@18}};
    WTRequire(!WTMigrateSkinRegionStyle(badStyle), @"do not bless malformed old values by stripping them");

    NSURL *draftURL = [dir URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"plist"]];
    WTWriteArchive(@{@"format":@1, @"date":NSDate.date, @"name":@"旧草稿", @"style":legacyStyle}, draftURL);
    WTSkinDocument *oldDraft = [WTSkinDocument documentsAt:dir error:NULL].firstObject;
    WTRequire(oldDraft && [oldDraft.style[WTSkinRegions] isEqual:WTTestVisualRegions()], @"legacy draft demotes behavior on read");
    NSURL *legacyPackage = [WTTestRoot URLByAppendingPathComponent:@"旧额头.wttskin"];
    NSMutableDictionary *archive = [@{@"format":@"WeTypeThemeSkin", @"schema":@1, @"name":@"旧皮肤",
                                       @"style":legacyStyle, @"files":@{}} mutableCopy];
    WTWriteArchive(archive, legacyPackage);
    WTSkinDocument *oldImported = WTImportSkin(legacyPackage, dir, NULL);
    WTRequire(oldImported && [oldImported.style[WTSkinRegions] isEqual:WTTestVisualRegions()], @"legacy skin import has no device settings");
    NSURL *exported = WTExportSkin(oldDraft, NULL);
    NSDictionary *exchange = [NSDictionary dictionaryWithContentsOfURL:exported error:NULL];
    WTRequire(exported && [exchange[@"style"][WTSkinRegions] isEqual:WTTestVisualRegions()], @"legacy draft re-export does not share behavior");
    archive[@"style"] = badStyle;
    WTWriteArchive(archive, legacyPackage);
    WTRequire(!WTImportSkin(legacyPackage, dir, NULL), @"invalid old behavior in an archive rejected");

    NSDictionary *deviceRegions = @{@"panel":@{@"radius":@12, @"extraTopBandLimit":@0}, @"toolbar":@{@"idle":@YES}};
    live[WTSkinRegions] = deviceRegions; // A different device has explicitly chosen zero.
    NSDictionary *merged = WTSkinMergedSettings(live, oldImported.style);
    WTRequire([merged[WTSkinRegions][@"panel"][@"extraTopBandLimit"] isEqual:@0] &&
              [merged[WTSkinRegions][@"toolbar"][@"idle"] isEqual:@YES] &&
              [merged[WTSkinRegions][@"panel"][@"radius"] isEqual:@30], @"applying old skin keeps zero and local idle but updates style");
    WTRequire([oldImported applyToSettings:live save:^BOOL(NSDictionary *values) {
        return values && [values[WTSkinRegions] isEqual:merged[WTSkinRegions]];
    } error:NULL], @"real apply path preserves device behavior");
    WTRequire([WTSkinMergedSettings(WTDefaults(), oldImported.style)[WTSkinRegions] isEqual:WTTestVisualRegions()],
              @"follow system and idle off survive applying old skin with non-default values");
    NSDictionary *cleared = WTSkinMergedSettings(live, WTSkinStyle(WTDefaults()));
    WTRequire([cleared[WTSkinRegions] isEqual:@{@"panel":@{@"extraTopBandLimit":@0},@"toolbar":@{@"idle":@YES}}],
              @"clearing all visual regions does not remove local settings");
    live[WTSkinRegions] = @{};
    NSDictionary *fresh = WTSkinMergedSettings(live, oldImported.style);
    WTRequire(!fresh[WTSkinRegions][@"panel"][@"extraTopBandLimit"] && !fresh[WTSkinRegions][@"toolbar"][@"idle"],
              @"skin cannot switch local behavior on");

    // Full backup still carries device preferences, including explicit zero.
    live[WTSkinRegions] = deviceRegions;
    NSURL *full = WTExportBackup(live, NO, NO, NULL, NULL);
    NSMutableArray *created = [NSMutableArray new];
    NSDictionary *restore = full ? WTStageBackup(full, WTDefaults(), created, NULL, NULL) : nil;
    WTRequire(restore && [restore[WTSkinRegions] isEqual:deviceRegions], @"complete backup retains explicit local behavior");
    for (NSNumber *height in @[@0,@12.5,@48]) {
        NSDictionary *targetRegions=@{@"panel":@{@"extraTopBandHeight":height},@"toolbar":@{@"idle":@YES}};
        live[WTSkinRegions]=targetRegions;
        WTRequire(!WTSkinStyle(live)[WTSkinRegions][@"panel"][@"extraTopBandHeight"], @"skin export excludes target gutter");
        NSDictionary *kept=WTSkinMergedSettings(live,oldImported.style)[WTSkinRegions][@"panel"];
        WTRequire([kept[@"extraTopBandHeight"] isEqual:height] && !kept[@"extraTopBandLimit"], @"old skin cannot replace target gutter");
        NSURL *targetBackup=WTExportBackup(live,NO,NO,NULL,NULL);
        NSDictionary *roundTrip=targetBackup ? WTStageBackup(targetBackup,WTDefaults(),created,NULL,NULL) : nil;
        WTRequire([roundTrip[WTSkinRegions] isEqual:targetRegions], @"full backup preserves actual target including zero");
    }
    NSURL *nativeFull = WTExportBackup(WTDefaults(), NO, NO, NULL, NULL);
    NSDictionary *reset = nativeFull ? WTStageBackup(nativeFull, live, created, NULL, NULL) : nil;
    WTRequire(reset && [reset[WTSkinRegions] isEqual:@{}], @"full restore of default settings reverts to follow system and idle off");
}

static void WTTestMotionDraft(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *dir = [WTTestRoot URLByAppendingPathComponent:@"Motion" isDirectory:YES];
    WTRequire([fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:NULL], @"motion library");
    WTSkinDocument *draft = [WTSkinDocument createAt:dir name:@"Plain" settings:WTDefaults() error:NULL];
    NSURL *file = WTExportSkin(draft, NULL);
    NSDictionary *plain = [NSDictionary dictionaryWithContentsOfURL:file error:NULL];
    WTRequire(file && !plain[@"style"][WTLetterKeyCapScale] && !plain[@"style"][WTFunctionKeyCapScale] && !plain[@"style"][WTSpaceKeyCapScale] && !plain[@"style"][WTKeyCapOverrides] && !plain[@"style"][WTSkinMotion] && !plain[@"style"][WTSkinGlass] && !plain[@"style"][WTSkinParts] && !plain[@"style"][WTSkinMaterials] && !plain[@"style"][WTSkinLegends] && !plain[@"style"][WTSkinRegions] && !plain[@"style"][WTSkinAmbient], @"disabled effects retain 0.4.3 package shape");
    WTSkinDocument *old = WTImportSkin(file, dir, NULL);
    WTRequire([old.style[WTLetterKeyCapScale] isEqual:@100] && [old.style[WTFunctionKeyCapScale] isEqual:@100] && [old.style[WTSpaceKeyCapScale] isEqual:@100] && [old.style[WTSkinMotion] isEqual:@{}] && [old.style[WTSkinGlass] isEqual:@{}] &&
              [old.style[WTSkinParts] isEqual:@{}] && [old.style[WTSkinMaterials] isEqual:@{}] && [old.style[WTSkinLegends] isEqual:@{}] && [old.style[WTSkinRegions] isEqual:@{}] && [old.style[WTSkinAmbient] isEqual:@{}], @"read plain 0.4.3 skin");
    [fm removeItemAtURL:file.URLByDeletingLastPathComponent error:NULL];
    for (NSString *press in @[@"none", @"spring", @"shrink", @"lift"]) {
        for (NSString *effect in @[@"none", @"flash", @"ripple", @"rays"]) {
            if ([press isEqual:@"none"] && [effect isEqual:@"none"]) continue;
            NSMutableDictionary *motion = [WTTestMotion() mutableCopy];
            motion[@"press"] = press;
            motion[@"effect"] = effect;
            NSMutableDictionary *next = [old.style mutableCopy];
            next[WTSkinMotion] = [motion copy];
            WTRequire([old edit:next error:NULL] && [old.style[WTSkinMotion] isEqual:motion],
                      @"save every combination of press and accent");
        }
    }
    NSDictionary *active = old.style;
    WTRequire([old edit:draft.style error:NULL] && ![old.style[WTSkinMotion] count] &&
              [old undo:NULL] && [old.style isEqual:active] && [old redo:NULL] &&
              ![WTSkinMergedSettings(active, old.style)[WTSkinMotion] count],
              @"disable, undo, redo and apply a plain skin without stale motion");
}

static void WTTestComponents(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *dir = [WTTestRoot URLByAppendingPathComponent:@"Components" isDirectory:YES];
    WTRequire([fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:NULL], @"component library");
    NSDictionary *font = WTMakeAsset(@"ttf", @"active"), *audio = WTMakeAsset(@"caf", @"audio");
    NSDictionary *other = WTMakeAsset(@"otf", @"unrelated"), *icon = WTMakeAsset(@"png", @"symbol");
    NSData *png = [[NSData alloc] initWithBase64EncodedString:
        @"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGMwdgn9DwADRgHM73L1cQAAAABJRU5ErkJggg==" options:0];
    WTRequire([png writeToURL:WTAssetURL(icon) atomically:YES], @"icon fixture");
    NSMutableDictionary *live = [WTDefaults() mutableCopy];
    live[WTFontLibrary] = @[font, other];
    live[WTFontAsset] = font;
    NSDictionary *special = WTMakeAsset(@"wav", @"special");
    live[WTAudioAsset] = audio;
    live[WTAudioGroups] = @{@"space":special, @"return":special, @"function":audio};
    WTRequire([WTClickGroupForKey(@"ini:SPACE") isEqual:@"space"] &&
              [WTClickGroupForKey(@"4:[KEY_ENTER]") isEqual:@"return"] &&
              [WTClickGroupForKey(@"ini:DEL") isEqual:@"delete"] &&
              [WTClickGroupForKey(@"ini:SHIFT") isEqual:@"function"] &&
              [WTClickGroupForKey(@"ini:A") isEqual:@"typing"] && !WTClickGroupForKey(nil), @"click group routing");
    live[WTLogoKey] = @{@"text":@"Logo", WTLogoSystemFont:@YES};
    live[WTSpaceKey] = @{@"text":@"Space", WTCaptionFontFile:font[@"file"]};
    live[WTIconAssets] = @{@"brand":@{@"hidden":@YES}, @"emoji":icon, @"idleTools":icon};
    live[@"elementMetrics"] = @{@"idleTools.iconSize":@26, @"idleTools.shiftX":@5, @"idleTools.shiftY":@(-7)};
    live[WTToolbarBackgroundVisible] = @NO;
    live[WTIdleToolsVisible] = @NO;
    live[WTIdleToolsTapAction] = @"translation";
    live[WTIdleToolsSwipeAction] = @"none";
    live[WTIdleToolsFollowIcon] = @NO;
    live[WTKeyLayouts] = @{@"5":@{@"1:A":@[@0,@0,@.1,@.15]}};
    live[WTKeyRemovals] = @{@"5":@{@"ini:CHANGE":@"space"}};
    live[WTKeyHitAreas] = @{@"5":@{@"1:A":@[@.1,@0,@.8,@1]}};
    live[WTKeyReplacementText] = @{@"5":@{@"1:A":@"private"}};
    WTSkinDocument *doc = [WTSkinDocument createAt:dir name:@"Parts" settings:live error:NULL];
    NSMutableDictionary *source = [doc.style mutableCopy];
    NSMutableDictionary *parts = [NSMutableDictionary new];
    for (NSString *name in @[@"layout", @"sound", @"font", @"icons", @"labels", @"bars"])
        parts[name] = WTSkinCapturePart(name, live);
    WTRequire(parts.count == 6 && WTSkinPartAssets(parts).count == 4, @"only referenced media");
    NSMutableDictionary *legacyBars = [parts[@"bars"] mutableCopy], *legacyTarget = [live mutableCopy];
    [legacyBars removeObjectsForKeys:@[WTIdleToolsVisible, WTIdleToolsTapAction, WTIdleToolsSwipeAction, WTIdleToolsFollowIcon]];
    WTRequire(WTSkinPartAssets(@{@"bars":legacyBars}) != nil, @"accept pre-toggle bars");
    WTApplySkinParts(legacyTarget, @{@"bars":legacyBars});
    WTRequire([legacyTarget[WTIdleToolsVisible] isEqual:@YES] &&
              [legacyTarget[WTIdleToolsTapAction] isEqual:@"open"] &&
              [legacyTarget[WTIdleToolsSwipeAction] isEqual:@"open"] &&
              [legacyTarget[WTIdleToolsFollowIcon] isEqual:@YES], @"legacy bars default to the four-grid behavior");
    source[WTSkinParts] = [parts copy];
    source[WTSkinGlass] = @{@"keys":@2, @"function":@1};
    WTRequire([doc edit:source error:NULL] && [doc undo:NULL] && ![doc.style[WTSkinParts] count] &&
              [doc redo:NULL] && [doc.style isEqual:source], @"undo component capture");
    NSURL *file = WTExportSkin(doc, NULL);
    NSDictionary *package = [NSDictionary dictionaryWithContentsOfURL:file error:NULL];
    WTRequire([package[@"files"] count] == 4 && !package[@"files"][other[@"file"]], @"omit unrelated library");
    NSURL *invalid = [WTTestRoot URLByAppendingPathComponent:@"BadPart.wttskin"];
    for (id payload in @[[NSData data], [NSMutableData dataWithLength:1024 * 1024 + 1], @"invalid"]) {
        NSMutableDictionary *archive = [package mutableCopy], *files = [package[@"files"] mutableCopy];
        files[audio[@"file"]] = payload;
        archive[@"files"] = files;
        WTWriteArchive(archive, invalid);
        WTRequire(!WTImportSkin(invalid, dir, NULL) && [WTSkinDocument documentsAt:dir error:NULL].count == 1,
                  @"reject empty, oversized or malformed audio before creating a draft");
    }
    WTSkinDocument *copy = WTImportSkin(file, dir, NULL);
    WTRequire(copy && [copy.style[WTSkinParts] count] == 6, @"component import");
    NSMutableDictionary *device = [WTDefaults() mutableCopy];
    device[WTFontLibrary] = @[other];
    device[WTFontAsset] = other;
    device[WTSpaceKey] = @{WTCaptionFontFile:other[@"file"]};
    device[WTKeyReplacementText] = live[WTKeyReplacementText];
    NSDictionary *merged = WTSkinMergedSettings(device, copy.style);
    WTRequire(merged && !merged[WTSkinParts] && [merged[WTKeyReplacementText] isEqual:device[WTKeyReplacementText]] &&
              [merged[WTFontLibrary] count] == 2 && [merged[WTFontLibrary] containsObject:other] &&
              ![merged[WTFontAsset][@"file"] isEqual:font[@"file"]] &&
              [merged[WTFontAsset][@"file"] isEqual:merged[WTSpaceKey][WTCaptionFontFile]] &&
              WTLogoUsesSystemFont(merged[WTLogoKey]) && ![merged[WTToolbarBackgroundVisible] boolValue] &&
              [merged[WTKeyRemovals] isEqual:live[WTKeyRemovals]] && [merged[WTKeyLayouts] count] && [merged[WTKeyHitAreas] isEqual:live[WTKeyHitAreas]] &&
              [merged[WTIconAssets][@"brand"][@"hidden"] boolValue], @"merge selections with device library");
    WTRequire(![copy applyToSettings:device save:^BOOL(__unused NSDictionary *settings) { return NO; } error:NULL] &&
              ![fm fileExistsAtPath:WTAssetURL(merged[WTFontAsset]).path] &&
              ![fm fileExistsAtPath:WTAssetURL(merged[WTAudioGroups][@"space"]).path] &&
              ![fm fileExistsAtPath:WTAssetURL(merged[WTAudioAsset]).path], @"failed save rolls back new media");
    WTRequire([copy applyToSettings:device save:^BOOL(NSDictionary *settings) {
        return WTSameAssetBytes(font, settings[WTFontAsset]) && WTSameAssetBytes(audio, settings[WTAudioAsset]) &&
               WTSameAssetBytes(special, settings[WTAudioGroups][@"space"]) &&
               [settings[WTAudioGroups][@"space"] isEqual:settings[WTAudioGroups][@"return"]] &&
               [settings[WTAudioLibrary] count] == 2 && WTSameAssetBytes(icon, settings[WTIconAssets][@"emoji"]) &&
               [settings[WTIdleToolsVisible] isEqual:@NO] && WTSameAssetBytes(icon, settings[WTIconAssets][@"idleTools"]) &&
               [settings[WTIdleToolsTapAction] isEqual:@"translation"] && [settings[WTIdleToolsSwipeAction] isEqual:@"none"] &&
               [settings[WTIdleToolsFollowIcon] isEqual:@NO] &&
               [settings[@"elementMetrics"] isEqual:live[@"elementMetrics"]];
    } error:NULL], @"publish fresh IDs only on apply");
    source[WTSkinParts] = @{@"labels":parts[@"labels"], @"sound":parts[@"sound"]};
    NSDictionary *partial = WTSkinMergedSettings(device, source);
    WTRequire([partial[WTSpaceKey][WTCaptionFontFile] isEqual:other[@"file"]] &&
              [partial[WTFontAsset] isEqual:other] && [partial[WTAudioAsset] isEqual:audio], @"independent selections");
    WTRequire([WTSkinMergedSettings(live, source)[WTKeyHitAreas] isEqual:live[WTKeyHitAreas]], @"omitted layout keeps local touch areas");
    source[WTSkinParts] = @{@"layout":@{WTKeyLayouts:@{}, WTLinkedKeyLayouts:@{}, WTKeySwaps:@[]}};
    NSDictionary *oldLayout = WTSkinMergedSettings(live, source);
    WTRequire(oldLayout && ![oldLayout[WTKeyRemovals] count] && ![oldLayout[WTKeyHitAreas] count], @"pre-0.4.8 layout works without hit overrides");
    WTRequire([WTSkinMergedSettings(live, doc.style)[WTKeyRemovals] isEqual:live[WTKeyRemovals]], @"skin retains removed keys");
    WTRequire([oldLayout[WTAudioGroups] isEqual:live[WTAudioGroups]], @"omitted sound keeps local overrides");
    source[WTSkinParts] = @{@"sound":@{WTAudioAsset:audio}};
    NSDictionary *single = WTSkinMergedSettings(live, source);
    WTRequire(single && ![single[WTAudioGroups] count], @"old sound component replaces overrides with its single click");
    source[WTSkinParts] = @{@"layout":@{WTExpandClipboard:@YES}};
    WTRequire(!WTSkinMergedSettings(device, source), @"reject unrelated settings inside components");
    source[WTSkinParts] = @{@"sound":@{WTAudioAsset:font}};
    WTRequire(!WTSkinMergedSettings(device, source), @"reject file kind mismatch");
    WTRequire([fm removeItemAtURL:[doc.imageDirectory URLByAppendingPathComponent:audio[@"file"]] error:NULL] &&
              !WTExportSkin(doc, NULL), @"fail export when a selected asset is absent");
    [fm removeItemAtURL:file.URLByDeletingLastPathComponent error:NULL];
}

int main(void) {
    @autoreleasepool {
        WTTestRoot = [NSFileManager.defaultManager.temporaryDirectory
            URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        WTRequire([NSFileManager.defaultManager createDirectoryAtURL:WTAssetDirectory()
                       withIntermediateDirectories:YES attributes:nil error:nil], @"create temporary asset store");

        NSLog(@"TEST: theme backup and archive validation");
        WTTestBackup();
        NSLog(@"TEST: private backup recovery");
        WTTestPrivateBackup();
        NSLog(@"TEST: local skin library");
        WTTestSkinLibrary();
        NSLog(@"TEST: skin import/export and invalid assets");
        WTTestSkinExchange();
        NSLog(@"TEST: device-local skin behavior");
        WTTestLocalSkinBehavior();
        NSLog(@"TEST: motion drafts");
        WTTestMotionDraft();
        NSLog(@"TEST: optional skin components");
        WTTestComponents();
        WTRequire(WTValidLegendText(@"键帽 ABC") && WTValidLegendText(@"1234567890123456") &&
                  WTValidLegendText(@"123456789012345🌙") && !WTValidLegendText(@"  ") &&
                  !WTValidLegendText(@"A\tB"), @"count composed characters and reject control text");
        [NSFileManager.defaultManager removeItemAtURL:WTTestRoot error:nil];
        NSLog(@"Theme backup tests passed");
    }
    return 0;
}
