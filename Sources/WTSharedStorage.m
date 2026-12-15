#import "WTAppGroupResolver.h"
#import <errno.h>
#import <stdio.h>
#import <sys/stat.h>
#import <sys/clonefile.h>

static BOOL WTStorageFailure(NSError **error, int code) {
    if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:code userInfo:nil];
    return NO;
}

// Inspect each component independently. Do not follow another app's symlink
// or resolve an unavailable group as an empty first installation.
static BOOL WTDirectory(NSURL *url, BOOL create, NSError **error) {
    struct stat st;
    NSString * __attribute__((objc_precise_lifetime)) component = url.path;
    const char *path = component.fileSystemRepresentation;
    if (lstat(path, &st) != 0) {
        if (!create || errno != ENOENT) return WTStorageFailure(error, errno);
        if (mkdir(path, 0700) != 0 && errno != EEXIST) return WTStorageFailure(error, errno);
        if (lstat(path, &st) != 0) return WTStorageFailure(error, errno);
    }
    return S_ISDIR(st.st_mode) || WTStorageFailure(error, ENOTDIR);
}

static BOOL WTCopyOldItem(NSURL *src, NSURL *dst, NSError **error) {
    struct stat st;
    if (lstat(src.path.fileSystemRepresentation, &st) != 0)
        return errno == ENOENT || WTStorageFailure(error, errno);
    if (!S_ISDIR(st.st_mode) && !S_ISREG(st.st_mode)) return WTStorageFailure(error, EINVAL);
    // APFS clones retain old bytes without shared writable inodes.
    if (clonefile(src.path.fileSystemRepresentation, dst.path.fileSystemRepresentation, CLONE_NOFOLLOW) == 0) return YES;
    return [NSFileManager.defaultManager copyItemAtURL:src toURL:dst error:error];
}

static BOOL WTImportLegacyGroup(NSURL *group, NSURL *stage, NSError **error) {
    // Copy only known WeType items. Never sweep the entire shared container,
    // other applications' Documents or the Library that contains the stage.
    NSArray *items = @[@"WeTypeTheme-v1.plist", @"WeTypeThemeAssets", @"WeTypeThemeAppearance",
        @"WeTypeThemeDiagnostics", @"WeTypeTheme-DiagnosticMode.plist",
        @"WeTypeTheme-KeyCatalog.plist", @"WeTypeTheme-KeyAppearanceCatalog.plist",
        @"WBDict", @"WBUin", @"VoiceFolder", @"KBFeature", @"KBReportSampleRatio"];
    for (NSString *name in items) {
        if (!WTCopyOldItem([group URLByAppendingPathComponent:name isDirectory:NO],
                           [stage URLByAppendingPathComponent:name isDirectory:NO], error)) return NO;
    }
    // Generic directory names may also belong to unrelated signed apps.
    NSDictionary *preferences = @{@"ABTest":@"com.wetype.TestMgrInfo.plist",
        @"Standalone":@"WBStandAloneAppPreference.plist", @"deviceSync":@"com.wetype.DeviceSyncGroupSharedInfo.plist"};
    for (NSString *name in preferences) {
        NSURL *parent = [group URLByAppendingPathComponent:name isDirectory:YES];
        NSError *issue = nil;
        if (!WTDirectory(parent, NO, &issue)) {
            if (issue.code == ENOENT || issue.code == ENOTDIR) continue;
            if (error) *error = issue;
            return NO;
        }
        NSURL *destination = [stage URLByAppendingPathComponent:name isDirectory:YES];
        if (!WTDirectory(destination, YES, error) ||
            !WTCopyOldItem([parent URLByAppendingPathComponent:preferences[name]],
                           [destination URLByAppendingPathComponent:preferences[name]], error)) return NO;
    }
    NSURL *users = [group URLByAppendingPathComponent:@"Users" isDirectory:YES];
    NSError *failure = nil;
    if (!WTDirectory(users, NO, &failure)) {
        if (failure.code == ENOENT) return YES;
        if (error) *error = failure;
        return NO;
    }
    NSArray *accounts = [NSFileManager.defaultManager contentsOfDirectoryAtPath:users.path error:error];
    if (!accounts) return NO;
    NSURL *target = [stage URLByAppendingPathComponent:@"Users" isDirectory:YES];
    NSCharacterSet *invalid = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
    for (NSString *name in accounts) {
        // WBPath uses a 32-character userMD5, including the signed-out zero ID.
        if (name.length != 32 || [name rangeOfCharacterFromSet:invalid].location != NSNotFound) continue;
        if (!WTDirectory(target, YES, error) ||
            !WTCopyOldItem([users URLByAppendingPathComponent:name isDirectory:YES],
                           [target URLByAppendingPathComponent:name isDirectory:YES], error)) return NO;
    }
    return YES;
}

NSURL *WTSharedDirectory(NSURL *group, BOOL transfer, NSError **error) {
    if (!group.isFileURL || !WTDirectory(group, NO, error)) return nil;
    NSURL *base = group;
    for (NSString *component in @[@"Library", @"Application Support", @"WeTypeTheme"]) {
        base = [base URLByAppendingPathComponent:component isDirectory:YES];
        if (!WTDirectory(base, YES, error)) return nil;
    }
    NSURL *root = [base URLByAppendingPathComponent:transfer ? @"Transfer" : @"Primary" isDirectory:YES];
    if (transfer) return WTDirectory(root, YES, error) ? root : nil;
    NSError *failure = nil;
    if (WTDirectory(root, NO, &failure)) return root;
    if (failure.code != ENOENT) {
        if (error) *error = failure;
        return nil;
    }

    // No lock across processes. A suspended keyboard must not block app launch.
    // Only a complete snapshot can win, even if a second process starts first.
    NSURL *stage = [base URLByAppendingPathComponent:
                    [@".import-" stringByAppendingString:NSUUID.UUID.UUIDString] isDirectory:YES];
    if (mkdir(stage.path.fileSystemRepresentation, 0700) != 0) {
        WTStorageFailure(error, errno);
        return nil;
    }
    failure = nil;
    if (WTImportLegacyGroup(group, stage, &failure)) {
        if (renamex_np(stage.path.fileSystemRepresentation, root.path.fileSystemRepresentation, RENAME_EXCL) == 0)
            return root;
        WTStorageFailure(&failure, errno);
    }
    [NSFileManager.defaultManager removeItemAtURL:stage error:NULL];
    if (WTDirectory(root, NO, NULL)) return root;
    if (error) *error = failure;
    return nil;
}
