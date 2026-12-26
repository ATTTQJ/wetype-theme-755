#import <Foundation/Foundation.h>

typedef NS_OPTIONS(NSUInteger, WTBackupKinds) {
    WTBackupFonts = 1, WTBackupSounds = 2
};

FOUNDATION_EXPORT BOOL WTBackupCaptionIsValid(id style, NSInteger maxMode);
FOUNDATION_EXPORT NSDictionary *WTBackupAssets(NSDictionary *settings, BOOL fonts, BOOL sounds);
FOUNDATION_EXPORT NSArray<NSString *> *WTBackupAssetNames(NSDictionary *settings);
FOUNDATION_EXPORT NSURL *WTExportBackup(NSDictionary *source, BOOL fonts, BOOL sounds,
                                     NSUInteger *missingCount, NSError **error);
FOUNDATION_EXPORT NSDictionary *WTStageBackup(NSURL *url, NSDictionary *current,
                                              NSMutableArray<NSURL *> *created, WTBackupKinds *includedKinds, NSError **error);
FOUNDATION_EXPORT BOOL WTCommitBackupRestore(NSDictionary *settings, NSArray<NSURL *> *created,
                                             BOOL (^save)(NSDictionary *values));

FOUNDATION_EXPORT void WTPreserveOmittedBackupAssets(NSMutableDictionary *settings, NSDictionary *local,
                                                     WTBackupKinds includedKinds);

// Call only after validating the complete old-name to imported asset mapping.
FOUNDATION_EXPORT void WTRemapSkinImages(NSMutableDictionary *settings, NSDictionary *replacement);
