#import "WTPrivateBackup.h"
#import "WTBackupArchive.h"
#import "WTNativeSettingsFile.h"
#import "WTThemeModel.h"
#import <errno.h>
#import <stdio.h>
#import <sys/stat.h>

// This module never asks the native manager to deserialize or save anything.
// Serialize callers in the host. Never treat a locked or unreadable file as absent.
static BOOL WTMissing(NSURL *url) {
    struct stat st;
    return url && lstat(url.fileSystemRepresentation, &st) != 0 && errno == ENOENT;
}

static BOOL WTEnsureDirectory(NSURL *url) {
    if (!url) return NO;
    struct stat st;
    if (lstat(url.fileSystemRepresentation, &st) != 0) {
        if (errno != ENOENT || (mkdir(url.fileSystemRepresentation, 0700) && errno != EEXIST)) return NO;
        if (lstat(url.fileSystemRepresentation, &st) != 0) return NO;
    }
    return S_ISDIR(st.st_mode);
}

static long long WTSize(NSURL *url) {
    struct stat st;
    if (!url || lstat(url.fileSystemRepresentation, &st) || !S_ISREG(st.st_mode)) return -1;
    return st.st_size;
}

static NSDictionary *WTManifest(NSURL *url) {
    long long size = WTSize(url);
    if (size <= 0 || size > 16 * 1024 * 1024) return nil;
    return [NSDictionary dictionaryWithContentsOfURL:url error:NULL];
}

// Commit only after staging all bytes on the destination volume. A concurrent
// save always wins over a missing-file repair.
static BOOL WTPublish(NSURL *stage, NSURL *target, BOOL bootstrap) {
    if (bootstrap && !WTMatchesKeyboardBootstrap(target)) return NO;
    return renamex_np(stage.fileSystemRepresentation, target.fileSystemRepresentation,
                      bootstrap ? 0 : RENAME_EXCL) == 0;
}

static NSURL *WTStage(NSURL *target) {
    return [target.URLByDeletingLastPathComponent URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
}

static BOOL WTCloneAsset(NSURL *from, NSURL *to, long long size) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *stage = WTStage(to);
    BOOL ok = size > 0 && [fm copyItemAtURL:from toURL:stage error:NULL] &&
              WTSize(stage) == size && WTPublish(stage, to, NO);
    if (!ok) [fm removeItemAtURL:stage error:NULL];
    return ok;
}

static WTBackupResult WTReconcileTheme(NSURL *root, NSURL *vault) {
    NSURL *file = [root URLByAppendingPathComponent:@"WeTypeTheme-v1.plist"];
    NSURL *manifest = [vault URLByAppendingPathComponent:@"theme.plist"];
    NSDictionary *saved = WTManifest(manifest);
    if (!saved && !WTMissing(manifest)) return WTBackupDeferred;
    BOOL restore = WTMissing(file);
    if (restore && !saved) return 0;
    NSDictionary *settings = restore ? saved[@"settings"] : WTManifest(file);
    if (![settings isKindOfClass:NSDictionary.class] || ![settings[WTEnabled] isKindOfClass:NSNumber.class])
        return WTBackupDeferred;
    NSDictionary *validated = WTValidatedSettings(settings);
    if (!validated[WTRevision]) return WTBackupDeferred;
    NSArray *names = WTBackupAssetNames(validated);
    if (!names) return WTBackupDeferred;
    NSDictionary *sizes = saved[@"sizes"];
    if (saved && ![sizes isKindOfClass:NSDictionary.class]) return WTBackupDeferred;
    NSURL *assets = [root URLByAppendingPathComponent:@"WeTypeThemeAssets" isDirectory:YES];
    NSURL *copies = [vault URLByAppendingPathComponent:@"Assets" isDirectory:YES];
    if (names.count && (!WTEnsureDirectory(assets) || !WTEnsureDirectory(copies))) return WTBackupDeferred;
    NSMutableDictionary *next = [NSMutableDictionary new];
    WTBackupResult result = 0;
    for (NSString *name in names) {
        // WTBackupAssetNames restricts names to UUIDs with supported extensions.
        NSURL *live = [assets URLByAppendingPathComponent:name];
        NSURL *copy = [copies URLByAppendingPathComponent:name];
        long long expected = [sizes[name] isKindOfClass:NSNumber.class] ? [sizes[name] longLongValue] : 0;
        if (restore && expected <= 0) return result | WTBackupDeferred;
        if (WTMissing(live)) {
            if (expected <= 0 || WTSize(copy) != expected || !WTCloneAsset(copy, live, expected))
                return result | WTBackupDeferred;
            result |= WTRecoveredTheme;
        }
        long long length = WTSize(live);
        if (length <= 0 || (expected && expected != length)) return result | WTBackupDeferred;
        if (WTMissing(copy) && !WTCloneAsset(live, copy, length)) return result | WTBackupDeferred;
        if (WTSize(copy) != length) return result | WTBackupDeferred;
        next[name] = @(length);
    }
    if (restore) {
        NSURL *stage = WTStage(file);
        if (![settings writeToURL:stage error:NULL] || !WTPublish(stage, file, NO)) {
            [NSFileManager.defaultManager removeItemAtURL:stage error:NULL];
            return result | WTBackupDeferred;
        }
        return result | WTRecoveredTheme;
    }
    if (![settings isEqual:saved[@"settings"]]) {
        if (![settings isEqual:WTManifest(file)] ||
            ![@{@"settings":settings, @"sizes":next} writeToURL:manifest atomically:YES]) return result | WTBackupDeferred;
        // UUID-named assets are immutable. Retire old copies only after the new manifest commits.
        for (NSString *old in sizes)
            if (!next[old] && [old isEqual:old.lastPathComponent] && [[NSUUID alloc] initWithUUIDString:old.stringByDeletingPathExtension])
                [NSFileManager.defaultManager removeItemAtURL:[copies URLByAppendingPathComponent:old] error:NULL];
    }
    return result;
}

static WTBackupResult WTAccountBackup(NSURL *directory, NSURL *snapshot, NSArray *generation, BOOL themeMissing) {
    NSURL *file = [directory URLByAppendingPathComponent:@"settings"];
    NSDictionary *entry = WTManifest(snapshot);
    NSData *known = entry[@"bytes"];
    if (!WTMissing(snapshot) && (![known isKindOfClass:NSData.class] || !known.length ||
        ![entry[@"generation"] isKindOfClass:NSArray.class])) return WTBackupDeferred;
    BOOL missing = WTMissing(file);
    BOOL changed = entry && ![generation isEqual:entry[@"generation"]];
    BOOL bootstrap = !missing && WTMatchesKeyboardBootstrap(file);
    WTBackupResult result = 0;
    NSData *bytes = nil;
    if (missing || (bootstrap && changed && themeMissing)) {
        if (!known) return 0;
        NSURL *stage = WTStage(file);
        if (![known writeToURL:stage options:NSDataWritingWithoutOverwriting error:NULL] ||
            !WTPublish(stage, file, !missing)) {
            [NSFileManager.defaultManager removeItemAtURL:stage error:NULL];
            return WTBackupDeferred;
        }
        result |= WTRecoveredNative;
        bytes = known;
    } else {
        // Never promote the keyboard's automatic initial save to a good backup.
        if (bootstrap) return WTBackupDeferred;
        bytes = WTReadNativeSnapshot(file);
        if (!bytes.length) return WTBackupDeferred;
        if (!changed && [known isEqual:bytes]) return 0;
    }
    // Keep a prior copy when accepting a new generation with no proof of an
    // automatic write. The user's newer data in the group takes precedence.
    if (changed && ![bytes isEqual:known] &&
        ![entry writeToURL:[snapshot URLByAppendingPathExtension:@"previous"] atomically:YES])
        return result | WTBackupDeferred;
    if (![@{@"generation":generation, @"bytes":bytes} writeToURL:snapshot atomically:YES])
        return result | WTBackupDeferred;
    return result;
}

WTBackupResult WTReconcilePrivateBackup(NSURL *root, NSURL *vault) {
    struct stat st;
    if (!root.isFileURL || !vault.isFileURL || lstat(root.fileSystemRepresentation, &st) ||
        !S_ISDIR(st.st_mode) || !WTEnsureDirectory(vault)) return WTBackupDeferred;
    NSArray *generation = @[@(st.st_ino), @(st.st_birthtimespec.tv_sec), @(st.st_birthtimespec.tv_nsec)];
    BOOL themeMissing = WTMissing([root URLByAppendingPathComponent:@"WeTypeTheme-v1.plist"]);
    NSURL *users = [root URLByAppendingPathComponent:@"Users" isDirectory:YES];
    NSURL *accounts = [vault URLByAppendingPathComponent:@"Accounts" isDirectory:YES];
    WTBackupResult result = 0;
    NSFileManager *fm = NSFileManager.defaultManager;
    if (WTEnsureDirectory(accounts) && (WTMissing(users) || WTEnsureDirectory(users))) {
        NSArray *live = WTMissing(users) ? @[] : [fm contentsOfDirectoryAtPath:users.path error:NULL];
        NSArray *saved = [fm contentsOfDirectoryAtPath:accounts.path error:NULL];
        if (!live || !saved) result |= WTBackupDeferred;
        else {
            NSMutableSet *names = [NSMutableSet setWithArray:live];
            [names addObjectsFromArray:saved];
            NSCharacterSet *invalid = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
            for (NSString *name in names) {
                if (name.length != 32 || [name rangeOfCharacterFromSet:invalid].location != NSNotFound) continue;
                NSURL *directory = [users URLByAppendingPathComponent:name isDirectory:YES];
                NSURL *snapshot = [accounts URLByAppendingPathComponent:name];
                // Do not resurrect an account deliberately removed from an intact group.
                if (WTMissing(directory)) {
                    NSDictionary *entry = WTManifest(snapshot);
                    if (!entry || [entry[@"generation"] isEqual:generation]) continue;
                }
                if (!WTEnsureDirectory(users) || !WTEnsureDirectory(directory)) { result |= WTBackupDeferred; continue; }
                result |= WTAccountBackup(directory, snapshot, generation, themeMissing);
            }
        }
    } else result |= WTBackupDeferred;
    return result | WTReconcileTheme(root, vault);
}
