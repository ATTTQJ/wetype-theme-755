#import "WTNativeSettingsFile.h"
#import <sys/stat.h>

id WTReadNativeKeyboardList(NSString *path, id (^decodeList)(NSData *data)) {
    if (!path.length) return nil;
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!handle) return nil;
    struct stat opened;
    const off_t limit = 4 * 1024 * 1024;
    id list = nil;
    if (fstat(handle.fileDescriptor, &opened) == 0 && S_ISREG(opened.st_mode) &&
        opened.st_size > 0 && opened.st_size <= limit) {
        NSData *data = [handle readDataUpToLength:(NSUInteger)opened.st_size error:NULL];
        if (data.length == (NSUInteger)opened.st_size) {
            list = decodeList(data);
            struct stat current;
            if (stat(path.fileSystemRepresentation, &current) != 0 ||
                current.st_dev != opened.st_dev || current.st_ino != opened.st_ino ||
                current.st_size != opened.st_size || current.st_ctimespec.tv_sec != opened.st_ctimespec.tv_sec ||
                current.st_ctimespec.tv_nsec != opened.st_ctimespec.tv_nsec) list = nil;
        }
    }
    [handle closeAndReturnError:NULL];
    return list;
}
