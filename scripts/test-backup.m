#import "../Sources/WTAssetStore.h"
#import "../Sources/WTBackupArchive.h"
#import "../Sources/WTPrivateBackup.h"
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
    NSDictionary *asset = @{@"file":[NSUUID.UUID.UUIDString stringByAppendingPathExtension:source.pathExtension],
                             @"name":source.lastPathComponent, @"postScript":kind == WTAssetFont ? @"TestFont" : @""};
    NSURL *destination = WTAssetURL(asset);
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

static void WTTestBackup(void) {
    NSDictionary *icon = WTMakeAsset(@"png", @"exported icon");
    NSDictionary *font = WTMakeAsset(@"ttf", @"exported font");
    NSDictionary *sound = WTMakeAsset(@"wav", @"exported sound");
    NSDictionary *deviceFont = WTMakeAsset(@"otf", @"device font");
    NSDictionary *deviceSound = WTMakeAsset(@"caf", @"device sound");

    NSMutableDictionary *source = [WTDefaults() mutableCopy];
    source[WTEnabled] = @YES;
    source[WTExpandClipboard] = @YES;
    source[WTRadius] = @12;
    source[WTIconAssets] = @{@"emoji":icon};
    source[WTFont] = @2;
    source[WTFontAsset] = font;
    source[WTFontLibrary] = @[font];
    source[WTLogoKey] = @{WTLogoSystemFont:@YES};
    source[WTSpaceKey] = @{WTCaptionFontFile:font[@"file"]};
    source[WTAudioAsset] = sound;
    source[WTAudioLibrary] = @[sound];
    source[WTRevision] = NSUUID.UUID.UUIDString;
    source[WTLiveApply] = @YES;

    NSMutableDictionary *local = [WTDefaults() mutableCopy];
    local[WTFont] = @1;
    local[WTFontAsset] = deviceFont;
    local[WTFontLibrary] = @[deviceFont];
    local[WTLogoKey] = @{WTCaptionFontFile:deviceFont[@"file"]};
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
        WTRequire([restored[WTExpandClipboard] isEqual:@YES], @"clipboard option travels without history");
        WTRequire([restored[WTRadius] isEqual:source[WTRadius]] && !restored[WTRevision] && !restored[WTLiveApply],
                  @"portable settings round trip without a live revision");
        WTRequire(WTSameAssetBytes(icon, restored[WTIconAssets][@"emoji"]), @"icon payload survives");
        WTRequire(created.count == 1u + includesFonts + includesAudio, @"only included assets are imported");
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
            WTRequire(WTSameAssetBytes(sound, restored[WTAudioAsset]), @"sound payload survives");
            WTRequire([restored[WTAudioLibrary] isEqual:@[restored[WTAudioAsset]]], @"sound library rebuilt");
        } else {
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
    WTRequire([restored[WTExpandClipboard] isEqual:@NO], @"old backup defaults to native folding");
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
    bad[@"settings"] = @{WTExpandClipboard:@"yes"};
    WTWriteArchive(bad, legacy);
    WTRequire(!WTStageBackup(legacy, local, created, NULL, NULL), @"reject invalid clipboard toggle");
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
    for (NSDictionary *asset in @[font, sound, icon])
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

int main(void) {
    @autoreleasepool {
        WTTestRoot = [NSFileManager.defaultManager.temporaryDirectory
            URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        WTRequire([NSFileManager.defaultManager createDirectoryAtURL:WTAssetDirectory()
                       withIntermediateDirectories:YES attributes:nil error:nil], @"create temporary asset store");

        WTTestBackup();
        WTTestPrivateBackup();
        [NSFileManager.defaultManager removeItemAtURL:WTTestRoot error:nil];
        NSLog(@"Theme backup tests passed");
    }
    return 0;
}
