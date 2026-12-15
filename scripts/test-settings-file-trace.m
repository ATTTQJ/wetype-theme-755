#import "../Sources/WTSettingsFileTrace.h"
#import "../Sources/WTLog.h"
#import <stdarg.h>

static NSURL *root;
static NSMutableArray<NSString *> *messages;
static NSUInteger reads;
static NSString *nativePath;
static NSString *userDirectory;
static BOOL containerAvailable;

NSURL *WTContainerURL(void) { return containerAvailable ? root : nil; }
NSString *WTDiagnosticPathTag(NSString *path) { return path.length ? @"tag" : @"—"; }
void WTLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    [messages addObject:[[NSString alloc] initWithFormat:format arguments:args]];
    va_end(args);
}

@interface WBPath : NSObject
+ (NSString *)wbUserGroup;
@end
@implementation WBPath
+ (NSString *)wbUserGroup { return userDirectory; }
@end

@interface WBAppSettingsObject : NSObject
- (instancetype)initWithContentsOfFile:(NSString *)path dataUpdated:(_Bool *)updated;
@end
@implementation WBAppSettingsObject
- (instancetype)initWithContentsOfFile:(NSString *)path dataUpdated:(_Bool *)updated {
    self = [super init];
    reads++;
    nativePath = path;
    if (updated) *updated = 1;
    return self;
}
@end

static void check(BOOL condition, NSString *label) {
    if (!condition) { NSLog(@"FAIL %@", label); exit(1); }
}
static BOOL logged(NSString *fragment) {
    for (NSString *line in messages) if ([line containsString:fragment]) return YES;
    return NO;
}

int main(void) {
    @autoreleasepool {
        NSFileManager *fm = NSFileManager.defaultManager;
        root = [fm.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSURL *user = [root URLByAppendingPathComponent:@"Users/hidden-account"];
        NSURL *file = [user URLByAppendingPathComponent:@"settings"];
        userDirectory = user.path;
        messages = [NSMutableArray new];
        WTInstallSettingsFileTrace(YES);
        check([[WBPath wbUserGroup] isEqual:userDirectory] && logged(@"共享根=无"), @"container unavailable at first resolution");
        containerAvailable = YES;
        check([fm createDirectoryAtURL:user withIntermediateDirectories:YES attributes:nil error:NULL], @"create fixture");
        _Bool updated = 0;
        WBAppSettingsObject *object = [[WBAppSettingsObject alloc] initWithContentsOfFile:file.path dataUpdated:&updated];
        check(object && reads == 1 && updated && [nativePath isEqual:file.path], @"native init arguments, return and out parameter");
        check(logged(@"原生用户目录=用户目录[tag] 目录") && logged(@"只读打开=POSIX:2"), @"existing directory and missing file");
        [messages removeAllObjects];
        object = [[WBAppSettingsObject alloc] initWithContentsOfFile:nil dataUpdated:NULL];
        check(object && reads == 2 && !nativePath && !logged(@"冷启动"), @"only the first native read is sampled");
        NSURL *other = [root URLByAppendingPathComponent:@"outside"];
        NSURL *unrelated = [other URLByAppendingPathComponent:@"settings"];
        check(![fm removeItemAtURL:unrelated error:NULL] && messages.count == 0, @"unrelated same name");
        NSError *error = nil;
        check(![fm removeItemAtPath:file.path error:&error] && error && logged(error.domain) && logged(@"成功=0"), @"failed remove preserves error");
        NSData *bytes = [@"original" dataUsingEncoding:NSUTF8StringEncoding];
        check([bytes writeToURL:file atomically:YES], @"create settings");
        [messages removeAllObjects];
        check([fm moveItemAtURL:file toURL:other error:NULL] && logged(@"moveItemAtURL:toURL:error:") && logged(@"成功=1"), @"move out");
        check([fm moveItemAtPath:other.path toPath:file.path error:NULL] && logged(@"moveItemAtPath:toPath:error:"), @"move in");
        NSURL *replacement = [root URLByAppendingPathComponent:@"replacement"];
        check([bytes writeToURL:replacement atomically:YES], @"create replacement");
        NSURL *result = nil;
        check([fm replaceItemAtURL:file withItemAtURL:replacement backupItemName:nil options:0 resultingItemURL:&result error:&error]
              && result && logged(@"replaceItemAtURL:") && [[NSData dataWithContentsOfURL:file] isEqual:bytes], @"replace forwards output URL");
        check([fm removeItemAtURL:user error:NULL] && logged(@"removeItemAtURL:error:") && logged(@"参数1=用户目录"), @"parent removal");
        check(logged(@"栈=") && logged(@"PID=") && !logged(@"hidden-account"), @"attribution without account path");
        for (NSString *ext in @[@"ttf", @"png", @"caf"]) {
            NSURL *asset = [root URLByAppendingPathComponent:[@"WeTypeThemeAssets/private-file." stringByAppendingString:ext]];
            [messages removeAllObjects];
            [fm removeItemAtURL:asset error:NULL];
            check(logged(@"操作开始") && logged(@"操作结束") && !logged(@"private-file"), @"asset removal traced privately");
        }
        check([fm removeItemAtURL:root error:NULL], @"cleanup");
    }
    return 0;
}
