#import "../Sources/WTNativeSettingsFile.h"

static void check(BOOL passed, NSString *description) {
    if (!passed) { NSLog(@"FAIL %@", description); exit(1); }
}

int main(void) {
    @autoreleasepool {
        NSURL *directory = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
        check([NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:NO
                                                      attributes:nil error:NULL], @"create fixture");
        NSURL *file = [directory URLByAppendingPathComponent:@"settings"];
        __block NSUInteger reads = 0;
        id (^decode)(NSData *) = ^id(NSData *data) { reads++; return data; };
        check(!WTReadNativeKeyboardList(file.path, decode), @"missing file");
        check([NSData.data writeToURL:file atomically:YES], @"write empty fixture");
        check(!WTReadNativeKeyboardList(file.path, decode) && reads == 0, @"empty input never reaches decoder");
        NSData *sample = [@"fixture" dataUsingEncoding:NSUTF8StringEncoding];
        check([sample writeToURL:file atomically:YES], @"write nonempty fixture");
        check([WTReadNativeKeyboardList(file.path, decode) isEqual:sample] && reads == 1, @"complete read");
        check(!WTReadNativeKeyboardList(file.path, ^id(__unused NSData *data) {
            check([sample writeToURL:file atomically:YES], @"replace with same bytes");
            return @[@1];
        }), @"discard a replaced file even when size matches");
        check(!WTReadNativeKeyboardList(file.path, ^id(__unused NSData *data) { return nil; }), @"absent list");
        check(WTReadNativeKeyboardList(file.path, ^id(__unused NSData *data) { return NSNull.null; }) == NSNull.null,
              @"explicit reset differs from missing input");
        check([NSFileManager.defaultManager removeItemAtURL:directory error:NULL], @"cleanup");
    }
    return 0;
}
