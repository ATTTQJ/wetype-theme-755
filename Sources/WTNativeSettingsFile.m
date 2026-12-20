#import "WTNativeSettingsFile.h"
#import <sys/stat.h>
#import <fcntl.h>

id WTReadNativeKeyboardList(NSString *path, id (^decodeList)(NSData *data)) {
    if (!path.length) return nil;
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW);
    if (fd < 0) return nil;
    NSFileHandle *handle = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
    struct stat opened;
    const off_t limit = 4 * 1024 * 1024;
    id list = nil;
    if (fstat(handle.fileDescriptor, &opened) == 0 && S_ISREG(opened.st_mode) &&
        opened.st_size > 0 && opened.st_size <= limit) {
        NSData *data = [handle readDataUpToLength:(NSUInteger)opened.st_size error:NULL];
        if (data.length == (NSUInteger)opened.st_size) {
            list = decodeList(data);
            struct stat current;
            if (lstat(path.fileSystemRepresentation, &current) != 0 ||
                current.st_dev != opened.st_dev || current.st_ino != opened.st_ino ||
                current.st_size != opened.st_size || current.st_ctimespec.tv_sec != opened.st_ctimespec.tv_sec ||
                current.st_ctimespec.tv_nsec != opened.st_ctimespec.tv_nsec) list = nil;
        }
    }
    [handle closeAndReturnError:NULL];
    return list;
}

NSData *WTReadNativeSnapshot(NSURL *file) {
    return WTReadNativeKeyboardList(file.path, ^id(NSData *data) { return data; });
}

static NSArray *WTFileIdentity(NSURL *url) {
    struct stat st;
    if (!url || lstat(url.fileSystemRepresentation, &st) || !S_ISREG(st.st_mode) || st.st_size <= 0) return nil;
    return @[@(st.st_dev), @(st.st_ino), @(st.st_size), @(st.st_ctimespec.tv_sec), @(st.st_ctimespec.tv_nsec)];
}

static NSURL *WTBootstrapMarker(NSURL *file) {
    return [file.URLByDeletingLastPathComponent URLByAppendingPathComponent:@".wtt-first-write.plist"];
}

void WTMarkKeyboardBootstrap(NSURL *file) {
    [WTFileIdentity(file) writeToURL:WTBootstrapMarker(file) atomically:YES];
}

BOOL WTMatchesKeyboardBootstrap(NSURL *file) {
    NSURL *marker = WTBootstrapMarker(file);
    struct stat st;
    if (lstat(marker.fileSystemRepresentation, &st) || !S_ISREG(st.st_mode) || st.st_size > 4096) return NO;
    return [WTFileIdentity(file) isEqual:[NSArray arrayWithContentsOfURL:marker error:NULL]];
}
