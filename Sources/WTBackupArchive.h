#import <Foundation/Foundation.h>

typedef NS_OPTIONS(NSUInteger, WTBackupKinds) {
    WTBackupFonts = 1, WTBackupSounds = 2
};

FOUNDATION_EXPORT NSArray<NSString *> *WTBackupAssetNames(NSDictionary *settings);
FOUNDATION_EXPORT NSURL *WTExportBackup(NSDictionary *source, BOOL fonts, BOOL sounds,
                                     NSUInteger *missingCount, NSError **error);
FOUNDATION_EXPORT NSDictionary *WTStageBackup(NSURL *url, NSDictionary *current,
                                              NSMutableArray<NSURL *> *created, WTBackupKinds *includedKinds, NSError **error);
FOUNDATION_EXPORT BOOL WTCommitBackupRestore(NSDictionary *settings, NSArray<NSURL *> *created,
                                             BOOL (^save)(NSDictionary *values));

FOUNDATION_EXPORT void WTPreserveOmittedBackupAssets(NSMutableDictionary *settings, NSDictionary *local,
                                                     WTBackupKinds includedKinds);
