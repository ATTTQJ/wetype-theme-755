#import <Foundation/Foundation.h>

typedef NS_OPTIONS(NSUInteger, WTBackupResult) {
    WTRecoveredNative = 1, WTRecoveredTheme = 2, WTBackupDeferred = 4
};

// Called only in the containing app. The keyboard has no access to vault.
FOUNDATION_EXPORT WTBackupResult WTReconcilePrivateBackup(NSURL *root, NSURL *vault);

FOUNDATION_EXPORT void WTBackupAfterSave(void);
