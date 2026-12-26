#import "WTTheme.h"
#import "WTAppGroupResolver.h"
#import "WTTarget.h"
#import "WTLogFlowPolicy.h"
#import <notify.h>
#import <os/log.h>
#import <CommonCrypto/CommonHMAC.h>
#import <stdatomic.h>
#import <unistd.h>
#import <sys/file.h>
#import <fcntl.h>
#import <errno.h>

static BOOL WTLogKeyboard;
static dispatch_queue_t WTLogQueue;
static NSObject *WTLogBatchKey;
static NSMutableArray<NSArray *> *WTLogBatch;
static NSUInteger WTLogBatchBytes;
static NSTimeInterval WTAppLogClearedAt;
static BOOL WTLogFlushScheduled;
static atomic_size_t WTLogQueuedBytes, WTLogIngressDropped;
// Writer-queue only. A suspended lock owner must not stall this queue or
// accumulate arbitrary retained records in the keyboard extension.
static NSUInteger WTLogQueueDropped, WTLogBatchDropped, WTLogLockBlocked;
static unsigned WTLogRetryAttempts;
static NSTimeInterval WTLogRetryAfter;
static atomic_llong WTDetailedUntil;
static NSString *WTDiagnosticSession;
static const NSUInteger WTLogLimit = 128 * 1024;
static const NSTimeInterval WTDetailDuration = 30 * 60;

static NSURL *WTLogURL(BOOL keyboard) {
    NSURL *base = keyboard ? WTContainerURL() :
        [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *directory = [base URLByAppendingPathComponent:@"WeTypeThemeDiagnostics" isDirectory:YES];
    return [directory URLByAppendingPathComponent:keyboard ? @"keyboard.txt" : @"app.txt" isDirectory:NO];
}

static NSString *WTLogUnavailableNotification(void) {
    return [WTReloadNotificationName() stringByAppendingString:@".diagnostic-write-failed"];
}

static NSString *WTDetailNotification(void) {
    return [WTReloadNotificationName() stringByAppendingString:@".diagnostic-mode"];
}

static NSString *WTFlushNotification(void) {
    return [WTReloadNotificationName() stringByAppendingString:@".diagnostic-flush"];
}

static NSURL *WTDetailModeURL(void) {
    return [WTContainerURL() URLByAppendingPathComponent:@"WeTypeTheme-DiagnosticMode.plist"];
}

static long long WTDiagnosticNow(void) { return (long long)NSDate.date.timeIntervalSince1970; }

BOOL WTDetailedDiagnosticsEnabled(void) {
    long long until = atomic_load_explicit(&WTDetailedUntil, memory_order_relaxed);
    return until > 0 && WTDiagnosticNow() < until;
}

static void WTLoadDetailMode(void) {
    NSURL *url = WTDetailModeURL();
    NSDictionary *mode = url ? [NSDictionary dictionaryWithContentsOfURL:url] : nil;
    NSNumber *until = mode[@"until"];
    NSString *session = mode[@"session"];
    long long timestamp = [until isKindOfClass:NSNumber.class] ? until.longLongValue : 0;
    if (![session isKindOfClass:NSString.class] || ![[NSUUID alloc] initWithUUIDString:session] ||
        timestamp <= WTDiagnosticNow() || timestamp > WTDiagnosticNow() + WTDetailDuration + 60) {
        timestamp = 0;
        session = nil;
    }
    @synchronized (WTLogBatchKey) { WTDiagnosticSession = [session copy]; }
    atomic_store_explicit(&WTDetailedUntil, timestamp, memory_order_relaxed);
}

NSString *WTDiagnosticPathTag(NSString *path) {
    NSString *session;
    @synchronized (WTLogBatchKey) { session = WTDiagnosticSession; }
    if (!session || ![path isKindOfClass:NSString.class] || !path.length) return @"—";
    NSData *key = [session dataUsingEncoding:NSUTF8StringEncoding];
    NSData *value = [path dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char code[32];
    CCHmac(kCCHmacAlgSHA256, key.bytes, key.length, value.bytes, value.length, code);
    return [NSString stringWithFormat:@"%02x%02x%02x%02x%02x%02x", code[0], code[1], code[2], code[3], code[4], code[5]];
}

static NSURL *WTPreviousLogURL(NSURL *file) { return [file URLByAppendingPathExtension:@"previous"]; }

// Both processes serialize keyboard-log rotation and clearing through this file.
static int WTLockKeyboardLog(NSError **error) {
    NSURL *directory = [WTLogURL(YES) URLByDeletingLastPathComponent];
    if (!directory || ![NSFileManager.defaultManager createDirectoryAtURL:directory
            withIntermediateDirectories:YES attributes:nil error:error]) return -1;
    NSURL *lock = [directory URLByAppendingPathComponent:@"clear-state"];
    int fd = open(lock.fileSystemRepresentation, O_RDWR | O_CREAT | O_CLOEXEC, 0600);
    if (fd >= 0 && flock(fd, LOCK_EX | LOCK_NB) == 0) return fd;
    int code = errno;
    if (fd >= 0) close(fd);
    if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:code userInfo:nil];
    return -1;
}

static void WTFlushLog(void);
static void WTScheduleLogFlush(void) {
    if (WTLogFlushScheduled) return;
    WTLogFlushScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), WTLogQueue, ^{
        WTLogFlushScheduled = NO;
        WTFlushLog();
    });
}

static void WTLogReportUnavailable(NSError *error) {
    static NSTimeInterval last;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (last && now-last < 5) return;
    last = now;
    os_log_error(OS_LOG_DEFAULT, "[WeTypeTheme] shared log temporarily unavailable %{public}@:%ld",
                 error.domain ?: @"no_app_group", (long)error.code);
    NSString *name = WTLogUnavailableNotification();
    if (name) notify_post(name.UTF8String);
}

static NSData *WTLogAccountingLine(void) {
    if (!WTLogQueueDropped && !WTLogBatchDropped && !WTLogLockBlocked) return nil;
    NSISO8601DateFormatter *date = [NSISO8601DateFormatter new];
    NSString *line = [NSString stringWithFormat:@"%@ %@ pid=%d 日志队列保护：锁/共享目录不可用次数=%lu，入口丢弃=%lu，待写记录丢弃=%lu\n",
        [date stringFromDate:NSDate.date], WTVersion, getpid(), (unsigned long)WTLogLockBlocked,
        (unsigned long)WTLogQueueDropped, (unsigned long)WTLogBatchDropped];
    return [line dataUsingEncoding:NSUTF8StringEncoding];
}

static void WTFlushLog(void) {
    WTLogQueueDropped += atomic_exchange_explicit(&WTLogIngressDropped, 0, memory_order_relaxed);
    if (!WTLogBatchBytes && !WTLogQueueDropped && !WTLogBatchDropped && !WTLogLockBlocked) return;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (WTLogKeyboard && now < WTLogRetryAfter) {
        WTScheduleLogFlush();
        return;
    }
    NSURL *url = WTLogURL(WTLogKeyboard);

    NSFileManager *files = NSFileManager.defaultManager;
    NSError *error = nil;
    int lockFD = WTLogKeyboard ? WTLockKeyboardLog(&error) : -1;
    if (WTLogKeyboard && lockFD < 0) {
        ++WTLogLockBlocked;
        WTLogRetryAfter = now + .9;
        WTLogReportUnavailable(error);
        if (WTLogMayRetry(WTLogRetryAttempts)) {
            ++WTLogRetryAttempts;
            WTScheduleLogFlush();
        }
        // Keep the bounded batch, since none of its bytes have been written.
        return;
    }
    WTLogRetryAfter = 0;
    WTLogRetryAttempts = 0;
    NSTimeInterval cleared = WTLogKeyboard ? 0 : WTAppLogClearedAt;
    if (lockFD >= 0 && pread(lockFD, &cleared, sizeof(cleared), 0) != sizeof(cleared)) cleared = 0;
    NSData *accounting = WTLogAccountingLine();
    NSMutableData *batch = [NSMutableData dataWithCapacity:WTLogBatchBytes + accounting.length];
    NSUInteger included = 0;
    for (NSArray *event in WTLogBatch) {
        if ([event[0] doubleValue] <= cleared) continue;
        NSData *entry = event[1];
        if (!WTLogBatchFits(batch.length, entry.length + accounting.length, WTLogLimit)) {
            ++WTLogBatchDropped;
            continue;
        }
        [batch appendData:entry];
        ++included;
    }
    // Reserved per-batch space in WTRecordEvent can normally fit the marker.
    // If the marker budget changed, persist it on a subsequent flush.
    accounting = WTLogAccountingLine();
    BOOL savedAccounting = accounting && WTLogBatchFits(batch.length, accounting.length, WTLogLimit);
    if (savedAccounting) [batch appendData:accounting];
    [WTLogBatch removeAllObjects];
    WTLogBatchBytes = 0;
    if (!batch.length) {
        if (lockFD >= 0) close(lockFD);
        return;
    }
    BOOL stored = NO;
    if ((!WTLogKeyboard || lockFD >= 0) && url && [files createDirectoryAtURL:[url URLByDeletingLastPathComponent]
              withIntermediateDirectories:YES attributes:nil error:&error]) {
        NSNumber *size = nil;
        [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        BOOL canAppend = YES;
        if (size && size.unsignedLongLongValue + batch.length > WTLogLimit) {
            NSURL *previous = WTPreviousLogURL(url);
            [files removeItemAtURL:previous error:nil];
            canAppend = [files moveItemAtURL:url toURL:previous error:&error];
        }
        if (canAppend && ![files fileExistsAtPath:url.path]) {
            stored = [batch writeToURL:url options:NSDataWritingAtomic error:&error];
        } else if (canAppend) {
            NSFileHandle *file = [NSFileHandle fileHandleForWritingToURL:url error:&error];
            if (file) {
                unsigned long long offset;
                stored = [file seekToEndReturningOffset:&offset error:&error] && [file writeData:batch error:&error];
                [file closeAndReturnError:nil];
            }
        }
    }
    if (lockFD >= 0) close(lockFD);
    static BOOL reported;
    if (WTLogKeyboard && !stored && !reported) {
        reported = YES;
        os_log_error(OS_LOG_DEFAULT, "[WeTypeTheme] shared log unavailable %{public}@:%ld",
                     error.domain ?: @"no_app_group", (long)error.code);
        NSString *name = WTLogUnavailableNotification();
        if (name) notify_post(name.UTF8String);
    }
    if (stored) {
        reported = NO;
        if (savedAccounting) WTLogQueueDropped = WTLogBatchDropped = WTLogLockBlocked = 0;
    } else WTLogBatchDropped += included;
}

void WTFlushDiagnostics(void) {
    if (WTLogQueue) dispatch_async(WTLogQueue, ^{ WTFlushLog(); });
}

void WTStartDiagnostics(BOOL keyboard) {
    WTLogKeyboard = keyboard;
    WTLogQueue = dispatch_queue_create("com.wetype-theme.diagnostics", DISPATCH_QUEUE_SERIAL);
    WTLogBatch = [NSMutableArray new];
    WTLogBatchKey = [NSObject new];
    WTLoadDetailMode();
    NSString *mode = WTDetailNotification(), *flush = WTFlushNotification();
    if (mode) {
        static int modeToken;
        notify_register_dispatch(mode.UTF8String, &modeToken, dispatch_get_main_queue(), ^(__unused int token) {
            WTLoadDetailMode();
        });
    }
    if (keyboard && flush) {
        static int flushToken;
        notify_register_dispatch(flush.UTF8String, &flushToken, WTLogQueue, ^(__unused int token) { WTFlushLog(); });
    }
    NSString *unavailable = WTLogUnavailableNotification();
    if (!keyboard && unavailable) {
        static int token;
        uint32_t status = notify_register_dispatch(unavailable.UTF8String,
            &token, dispatch_get_main_queue(), ^(__unused int deliveredToken) {
                 WTLog(@"键盘共享日志暂时不可写，可能尚有未写记录；请稍后重试导出或查看设备控制台");
            });
        if (status != NOTIFY_STATUS_OK) WTLog(@"诊断监听状态=%u", status);
    }
    NSURL *root = WTContainerURL();
    NSDictionary *info = root ? [NSFileManager.defaultManager attributesOfItemAtPath:root.path error:NULL] : nil;
    WTLog(@"已加载到 %@ 共享组=%@ 选组结果=%@ 容器可用=%d 独立目录=%@ ino=%@",
          keyboard ? @"wxkb_plugin" : @"wxkb", WTResolvedAppGroup() ?: @"none",
          WTAppGroupResolutionStatus(), root != nil, root ? @"Library/Application Support/WeTypeTheme/Primary" : @"不可用", info[NSFileSystemFileNumber]);
}

static void WTRecordEvent(NSString *event) {
    os_log(OS_LOG_DEFAULT, "[WeTypeTheme %{public}@] %{public}@", WTVersion, event);
    if (!WTLogQueue) return;
    size_t cost = WTLogIngressCost(event.length);
    if (!WTLogReserveIngress(&WTLogQueuedBytes, cost)) {
        if (!atomic_fetch_add_explicit(&WTLogIngressDropped, 1, memory_order_relaxed)) {
            // Emit at most one immediate notice per unreported overflow
            // episode, even if this process is terminated before disk recovery.
            os_log_error(OS_LOG_DEFAULT, "[WeTypeTheme] diagnostic queue at capacity; records are counted as dropped");
            dispatch_async(WTLogQueue, ^{ WTScheduleLogFlush(); });
        }
        return;
    }

    NSDate *time = [NSDate date];
    NSTimeInterval uptime = NSProcessInfo.processInfo.systemUptime;
    dispatch_async(WTLogQueue, ^{
        atomic_fetch_sub_explicit(&WTLogQueuedBytes, cost, memory_order_relaxed);
        static NSISO8601DateFormatter *dateFormatter;
        if (!dateFormatter) dateFormatter = [NSISO8601DateFormatter new];
        NSString *line = [NSString stringWithFormat:@"%@ %@ pid=%d uptime=%.3f %@\n",
                          [dateFormatter stringFromDate:time], WTVersion, getpid(), uptime, event];
        NSData *entry = [line dataUsingEncoding:NSUTF8StringEncoding];
        // Keep a small margin for the diagnostic accounting line. Under a
        // stalled writer discard oldest records rather than losing recent context.
        NSUInteger budget = WTLogLimit - 512;
        if (!entry.length || entry.length > budget) { ++WTLogBatchDropped; WTScheduleLogFlush(); return; }
        if (!WTLogBatchFits(WTLogBatchBytes, entry.length, budget)) WTFlushLog();
        while (!WTLogBatchFits(WTLogBatchBytes, entry.length, budget) && WTLogBatch.count) {
            WTLogBatchBytes -= [WTLogBatch.firstObject[1] length];
            [WTLogBatch removeObjectAtIndex:0];
            ++WTLogBatchDropped;
        }
        [WTLogBatch addObject:@[@(time.timeIntervalSince1970), entry]];
        WTLogBatchBytes += entry.length;
        if (WTLogBatchBytes >= 8192) WTFlushLog();
        WTScheduleLogFlush();
    });
}

void WTLog(NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *event = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    WTRecordEvent(event);
}

void WTTrace(NSString *format, ...) {
    if (!WTDetailedDiagnosticsEnabled()) return;
    va_list arguments;
    va_start(arguments, format);
    NSString *event = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    WTRecordEvent([@"详细记录 " stringByAppendingString:event]);
}

#if WT_BUILD_APP
static NSError *WTClearLogFiles(void) {
    NSError *error = nil;
    int fd = WTLockKeyboardLog(&error);
    if (fd < 0) {
        if ([error.domain isEqual:NSPOSIXErrorDomain] && (error.code == EWOULDBLOCK || error.code == EAGAIN))
            return [NSError errorWithDomain:@"WeTypeTheme" code:2
                userInfo:@{NSLocalizedDescriptionKey:@"键盘暂时正在写入共享日志，请稍后再试。"}];
        return error ?: [NSError errorWithDomain:@"WeTypeTheme" code:1
            userInfo:@{NSLocalizedDescriptionKey:@"当前无法打开共享日志目录。"}];
    }
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if (pwrite(fd, &now, sizeof(now), 0) == sizeof(now)) {
        WTAppLogClearedAt = now;
        [WTLogBatch removeAllObjects];
        WTLogBatchBytes = 0;
        WTLogQueueDropped = WTLogBatchDropped = WTLogLockBlocked = 0;
        atomic_exchange_explicit(&WTLogIngressDropped, 0, memory_order_relaxed);
        for (NSNumber *keyboard in @[@NO, @YES]) {
            NSURL *url = WTLogURL(keyboard.boolValue);
            for (NSURL *file in @[url, WTPreviousLogURL(url)]) {
                NSError *failure = nil;
                if (![NSFileManager.defaultManager removeItemAtURL:file error:&failure] &&
                    !(failure.code == NSFileNoSuchFileError && [failure.domain isEqual:NSCocoaErrorDomain]))
                    error = failure;
            }
        }
    } else error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
    close(fd);
    return error;
}

static NSString *WTReadableLog(NSString *contents) {
    if (!contents.length) return @"";
    // Retained 0.3.13 logs use English event names. Keep their timestamps, identifiers and error codes.
    NSDictionary *terms = @{
        @"native settings reload begin":@"原生设置开始重读", @"native settings reload end":@"原生设置重读结束",
        @"native settings save begin":@"原生设置开始保存", @"native settings save end":@"原生设置保存结束",
        @"native settings decode begin":@"原生设置开始解码", @"native settings decode returned":@"原生设置解码结束",
        @"native settings change":@"修改原生设置", @"custom font memory registered=":@"自定义字体注册成功=",
        @"custom font file unreadable":@"自定义字体文件不可读", @"font selection=built-in":@"使用内置字体",
        @"keyboard appeared":@"键盘已显示", @"keyboard disappeared":@"键盘已收起",
        @"keyboard panel switching":@"键盘切换面板", @"keyboard toolbar opened":@"工具栏已打开",
        @"keyboard toolbar closed":@"工具栏已关闭", @"settings entry attached":@"已显示键盘外观入口",
        @"no acknowledgement yet":@"尚未收到回执", @"keyboard acknowledgement":@"键盘已确认",
        @"reload sent":@"已发送重载通知", @"reload retried":@"已重试重载通知",
        @"user marked native settings reset":@"用户标记原生设置复位", @"saved revision=":@"已保存配置 版本=",
        @" scope=shared":@" 范围=共享目录", @" stat_error=":@" 文件状态错误=", @" vibration=":@" 震动=",
        @" haptic_level=":@" 触感档位=", @" smart_spelling=":@" 智能拼写=", @" spelling_correction=":@" 拼写纠错=",
        @" bytes=":@" 字节=", @" usable=":@" 可用=", @" full_access=":@" 完全访问=", @" detail ":@" 详细记录 "
    };
    NSMutableString *text = [contents mutableCopy];
    for (NSString *term in terms)
        [text replaceOccurrencesOfString:term withString:terms[term] options:NSLiteralSearch range:NSMakeRange(0, text.length)];
    return text;
}

static NSString *WTLogContents(BOOL keyboard) {
    NSURL *url = WTLogURL(keyboard);
    if (!url) return @"共享容器不可用。";
    NSError *error = nil;
    NSString *contents = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:&error];
    NSString *previous = [NSString stringWithContentsOfURL:WTPreviousLogURL(url) encoding:NSUTF8StringEncoding error:nil];
    if (previous.length) return WTReadableLog([previous stringByAppendingString:contents ?: @""]);
    if (!contents.length && [error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError) return @"暂无日志。";
    return contents.length ? WTReadableLog(contents) : [NSString stringWithFormat:@"暂无可读日志（%@ %ld）。",
                                           error.domain ?: @"空文件", (long)error.code];
}

static NSString *WTDiagnosticFontFile(NSDictionary *asset) {
    NSURL *url = WTAssetURL(asset);
    NSString *tag = WTDiagnosticPathTag(asset[@"file"]);
    if (!url) return [NSString stringWithFormat:@"引用或共享目录不可用 · 素材标记=%@", tag];
    NSError *error = nil;
    NSFileHandle *file = [NSFileHandle fileHandleForReadingFromURL:url error:&error];
    if (file) {
        [file closeAndReturnError:nil];
        return [NSString stringWithFormat:@"文件可打开 · 素材标记=%@", tag];
    }
    return [NSString stringWithFormat:@"文件打不开（%@ %ld）· 素材标记=%@", error.domain, (long)error.code, tag];
}

static NSString *WTDiagnosticCaptionFont(NSDictionary *settings, NSString *styleKey) {
    NSDictionary *style = settings[styleKey];
    if ([styleKey isEqual:WTLogoKey] && WTLogoUsesSystemFont(style)) return @"系统字体";
    NSString *file = WTValidatedCaptionFontFile(style[WTCaptionFontFile]);
    return file ? [@"独立字体 · " stringByAppendingString:WTDiagnosticFontFile(@{@"file":file})] : @"跟随全局";
}

void WTReadDiagnosticReport(void (^completion)(NSString *report)) {
    NSString *systemVersion = UIDevice.currentDevice.systemVersion;
    NSString *nativeSettings = WTNativeSettingsDiagnosticSummary();
    NSString *flush = WTFlushNotification();
    if (flush) notify_post(flush.UTF8String);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), WTLogQueue, ^{
        WTFlushLog();
        NSString *status = nil;
        NSDictionary *settings = WTReadSettingsWithStatus(&status);
        NSDictionary *font = settings[WTFontAsset];
        NSString *globalFont = font.count ? [@"自定义 · " stringByAppendingString:WTDiagnosticFontFile(font)] :
            [NSString stringWithFormat:@"内置选项 %@", settings[WTFont] ?: @0];
        NSString *report = [NSString stringWithFormat:
            @"WeTypeTheme %@ · iOS %@\nApp Group %@ · %@\n日志时间 UTC · 详细诊断 %@\n主题配置读取 %@ · revision %@ · 启用 %@ · 圆角 %@ · 间距 %@\n"
             @"字体（主程序检查） 全局=%@ · Logo=%@ · 空格=%@\n原生设置（采集时） %@\n\n主程序 wxkb\n%@\n\n键盘扩展 wxkb_plugin\n%@",
            WTVersion, systemVersion, WTResolvedAppGroup() ?: @"无", WTAppGroupResolutionStatus(),
            WTDetailedDiagnosticsEnabled() ? @"开启" : @"关闭", status, settings[WTRevision] ?: @"无",
            settings[WTEnabled], settings[WTRadius], settings[WTGap], globalFont,
            WTDiagnosticCaptionFont(settings, WTLogoKey), WTDiagnosticCaptionFont(settings, WTSpaceKey),
            nativeSettings, WTLogContents(NO), WTLogContents(YES)];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(report); });
    });
}

@interface WTDiagnosticsViewController : UIViewController
@property(nonatomic, strong) UITextView *reportView;
@property(nonatomic, strong) UISwitch *detailSwitch;
@end

@implementation WTDiagnosticsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"诊断日志";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.detailSwitch = [UISwitch new];
    self.detailSwitch.accessibilityLabel = @"详细诊断，开启后记录 30 分钟";
    [self.detailSwitch addTarget:self action:@selector(toggleDetail:) forControlEvents:UIControlEventValueChanged];
    UILabel *detailLabel = [UILabel new];
    detailLabel.text = @"详细诊断";
    detailLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    detailLabel.adjustsFontForContentSizeCategory = YES;
    UIButton *mark = [UIButton buttonWithType:UIButtonTypeSystem];
    [mark setTitle:@"标记异常" forState:UIControlStateNormal];
    [mark addTarget:self action:@selector(markReset) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *controls = [[UIStackView alloc] initWithArrangedSubviews:@[detailLabel, self.detailSwitch, [UIView new], mark]];
    controls.alignment = UIStackViewAlignmentCenter;
    controls.spacing = 10;
    controls.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:controls];
    self.reportView = [UITextView new];
    self.reportView.translatesAutoresizingMaskIntoConstraints = NO;
    self.reportView.editable = NO;
    self.reportView.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.reportView.textContainerInset = UIEdgeInsetsMake(12, 16, 16, 16);
    self.reportView.accessibilityLabel = @"主程序与键盘扩展日志";
    [self.view addSubview:self.reportView];
    UILayoutGuide *safeArea = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.reportView.leadingAnchor constraintEqualToAnchor:safeArea.leadingAnchor],
        [self.reportView.trailingAnchor constraintEqualToAnchor:safeArea.trailingAnchor],
        [controls.topAnchor constraintEqualToAnchor:safeArea.topAnchor constant:8],
        [controls.leadingAnchor constraintEqualToAnchor:safeArea.leadingAnchor constant:16],
        [controls.trailingAnchor constraintEqualToAnchor:safeArea.trailingAnchor constant:-16],
        [controls.heightAnchor constraintGreaterThanOrEqualToConstant:44],
        [self.reportView.topAnchor constraintEqualToAnchor:controls.bottomAnchor],
        [self.reportView.bottomAnchor constraintEqualToAnchor:safeArea.bottomAnchor]
    ]];
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithTitle:@"导出" style:UIBarButtonItemStylePlain
                                      target:self action:@selector(exportReport:)],
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemTrash target:self action:@selector(confirmClear)],
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                     target:self action:@selector(refreshReport)]
    ];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshReport];
}

- (void)refreshReport {
    self.detailSwitch.on = WTDetailedDiagnosticsEnabled();
    __weak WTDiagnosticsViewController *weakSelf = self;
    WTReadDiagnosticReport(^(NSString *report) {
        weakSelf.reportView.text = report;
    });
}

- (void)confirmClear {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清除诊断日志？"
        message:@"清除主程序和键盘的当前及历史日志。之后发生的事件会继续记录。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"清除" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        dispatch_async(WTLogQueue, ^{
            NSError *error = WTClearLogFiles();
            dispatch_async(dispatch_get_main_queue(), ^{
                if (error) {
                    UIAlertController *notice = [UIAlertController alertControllerWithTitle:@"日志未完全清除"
                        message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
                    [notice addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
                    [self presentViewController:notice animated:YES completion:nil];
                }
                [self refreshReport];
            });
        });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)toggleDetail:(UISwitch *)control {
    NSURL *url = WTDetailModeURL();
    NSDictionary *mode = control.on ? @{@"until":@(WTDiagnosticNow() + (long long)WTDetailDuration),
                                       @"session":NSUUID.UUID.UUIDString} : @{};
    if (!url || ![mode writeToURL:url atomically:YES]) {
        control.on = WTDetailedDiagnosticsEnabled();
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"详细诊断未能设置"
                        message:@"当前无法写入键盘共享目录。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    WTLoadDetailMode();
    NSString *name = WTDetailNotification();
    if (name) notify_post(name.UTF8String);
    WTLog(@"详细诊断 %@", control.on ? @"开启 30 分钟" : @"关闭");
    if (control.on) WTTraceNativeSettings(@"详细诊断已开启");
    [self refreshReport];
}

- (void)markReset {
    WTLog(@"用户标记原生设置或触感异常");
    WTTraceNativeSettings(@"手动标记异常");
    [self refreshReport];
}

- (void)exportReport:(UIBarButtonItem *)sender {
    __weak WTDiagnosticsViewController *weakSelf = self;
    WTReadDiagnosticReport(^(NSString *report) {
        WTDiagnosticsViewController *controller = weakSelf;
        if (!controller.view.window || controller.presentedViewController) return;
        controller.reportView.text = report;
        NSURL *directory = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:
                            NSUUID.UUID.UUIDString isDirectory:YES];
        NSURL *file = [directory URLByAppendingPathComponent:@"WeTypeTheme-诊断日志.txt" isDirectory:NO];
        NSError *error = nil;
        NSFileManager *files = NSFileManager.defaultManager;
        if (![files createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:&error] ||
            ![report writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
            [files removeItemAtURL:directory error:nil];
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"日志导出失败"
                                         message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
            [controller presentViewController:alert animated:YES completion:nil];
            return;
        }
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[file]
                                                                             applicationActivities:nil];
        share.popoverPresentationController.barButtonItem = sender;
        share.completionWithItemsHandler = ^(__unused UIActivityType type, __unused BOOL completed,
                                             __unused NSArray *items, __unused NSError *activityError) {
            [files removeItemAtURL:directory error:nil];
        };
        [controller presentViewController:share animated:YES completion:nil];
    });
}
@end

UIViewController *WTDiagnosticsController(void) {
    return [WTDiagnosticsViewController new];
}
#endif
