#import "WTTheme.h"
#import "WTAppGroupResolver.h"
#import "WTTarget.h"
#import <notify.h>
#import <os/log.h>
#import <CommonCrypto/CommonHMAC.h>
#import <stdatomic.h>
#import <unistd.h>

static BOOL WTLogKeyboard;
static dispatch_queue_t WTLogQueue;
static NSObject *WTLogBatchKey;
static NSMutableData *WTLogBatch;
static BOOL WTLogFlushScheduled;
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
    if (!session || !path.length) return @"—";
    NSData *key = [session dataUsingEncoding:NSUTF8StringEncoding];
    NSData *value = [path dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char code[32];
    CCHmac(kCCHmacAlgSHA256, key.bytes, key.length, value.bytes, value.length, code);
    return [NSString stringWithFormat:@"%02x%02x%02x%02x%02x%02x", code[0], code[1], code[2], code[3], code[4], code[5]];
}

static NSURL *WTPreviousLogURL(NSURL *file) { return [file URLByAppendingPathExtension:@"previous"]; }

static void WTFlushLog(void) {
    if (!WTLogBatch.length) return;
    NSURL *url = WTLogURL(WTLogKeyboard);
    NSData *batch = [WTLogBatch copy];
    [WTLogBatch setLength:0];
    NSFileManager *files = NSFileManager.defaultManager;
    NSError *error = nil;
    BOOL stored = NO;
    if (url && [files createDirectoryAtURL:[url URLByDeletingLastPathComponent]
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
    static BOOL reported;
    if (WTLogKeyboard && !stored && !reported) {
        reported = YES;
        os_log_error(OS_LOG_DEFAULT, "[WeTypeTheme] shared log unavailable %{public}@:%ld",
                     error.domain ?: @"no_app_group", (long)error.code);
        NSString *name = WTLogUnavailableNotification();
        if (name) notify_post(name.UTF8String);
    }
    if (stored) reported = NO;
}

void WTFlushDiagnostics(void) {
    if (WTLogQueue) dispatch_async(WTLogQueue, ^{ WTFlushLog(); });
}

void WTStartDiagnostics(BOOL keyboard) {
    WTLogKeyboard = keyboard;
    WTLogQueue = dispatch_queue_create("com.wetype-theme.diagnostics", DISPATCH_QUEUE_SERIAL);
    WTLogBatch = [NSMutableData new];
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
                WTLog(@"keyboard reported shared diagnostic log unavailable; see device Console");
            });
        if (status != NOTIFY_STATUS_OK) WTLog(@"diagnostic observer status=%u", status);
    }
    WTLog(@"loaded in %@ group=%@ selection=%@ container=%d", keyboard ? @"wxkb_plugin" : @"wxkb",
          WTResolvedAppGroup() ?: @"none", WTAppGroupResolutionStatus(), WTStoreAvailable());
}

static void WTRecordEvent(NSString *event) {
    os_log(OS_LOG_DEFAULT, "[WeTypeTheme %{public}@] %{public}@", WTVersion, event);
    if (!WTLogQueue) return;

    NSDate *time = [NSDate date];
    NSTimeInterval uptime = NSProcessInfo.processInfo.systemUptime;
    dispatch_async(WTLogQueue, ^{
        static NSISO8601DateFormatter *dateFormatter;
        if (!dateFormatter) dateFormatter = [NSISO8601DateFormatter new];
        NSString *line = [NSString stringWithFormat:@"%@ %@ pid=%d uptime=%.3f %@\n",
                          [dateFormatter stringFromDate:time], WTVersion, getpid(), uptime, event];
        NSData *entry = [line dataUsingEncoding:NSUTF8StringEncoding];
        if (!entry.length || entry.length > WTLogLimit) return;
        if (WTLogBatch.length + entry.length > WTLogLimit) WTFlushLog();
        [WTLogBatch appendData:entry];
        if (WTLogBatch.length >= 8192) WTFlushLog();
        if (WTLogFlushScheduled) return;
        WTLogFlushScheduled = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), WTLogQueue, ^{
            WTLogFlushScheduled = NO;
            WTFlushLog();
        });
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
    WTRecordEvent([@"detail " stringByAppendingString:event]);
}

#if WT_BUILD_APP
static NSString *WTLogContents(BOOL keyboard) {
    NSURL *url = WTLogURL(keyboard);
    if (!url) return @"共享容器不可用。";
    NSError *error = nil;
    NSString *contents = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:&error];
    NSString *previous = [NSString stringWithContentsOfURL:WTPreviousLogURL(url) encoding:NSUTF8StringEncoding error:nil];
    if (previous.length) return [previous stringByAppendingString:contents ?: @""];
    return contents.length ? contents : [NSString stringWithFormat:@"暂无可读日志（%@ %ld）。",
                                           error.domain ?: @"空文件", (long)error.code];
}

void WTReadDiagnosticReport(void (^completion)(NSString *report)) {
    NSString *systemVersion = UIDevice.currentDevice.systemVersion;
    NSString *flush = WTFlushNotification();
    if (flush) notify_post(flush.UTF8String);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), WTLogQueue, ^{
        WTFlushLog();
        NSString *status = nil;
        NSDictionary *settings = WTReadSettingsWithStatus(&status);
        NSString *report = [NSString stringWithFormat:
            @"WeTypeTheme %@ · iOS %@\nApp Group %@ · %@\n日志时间 UTC · 详细诊断 %@\n主题配置读取 %@ · revision %@ · 启用 %@ · 圆角 %@ · 间距 %@\n\n主程序 wxkb\n%@\n\n键盘扩展 wxkb_plugin\n%@",
            WTVersion, systemVersion, WTResolvedAppGroup() ?: @"无", WTAppGroupResolutionStatus(),
            WTDetailedDiagnosticsEnabled() ? @"开启" : @"关闭", status, settings[WTRevision] ?: @"无",
            settings[WTEnabled], settings[WTRadius], settings[WTGap], WTLogContents(NO), WTLogContents(YES)];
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
    [mark setTitle:@"标记复位" forState:UIControlStateNormal];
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
    WTLog(@"detailed diagnostics %@", control.on ? @"enabled for 30 min" : @"disabled");
    if (control.on) WTTraceNativeSettings(@"detail enabled");
    [self refreshReport];
}

- (void)markReset {
    WTLog(@"user marked native settings reset");
    WTTraceNativeSettings(@"user reset marker");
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
