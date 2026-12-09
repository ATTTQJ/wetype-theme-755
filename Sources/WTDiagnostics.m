#import "WTTheme.h"
#import "WTAppGroupResolver.h"
#import "WTTarget.h"
#import <notify.h>
#import <os/log.h>
#import <unistd.h>

static BOOL WTLogKeyboard;
static dispatch_queue_t WTLogQueue;
static const NSUInteger WTLogLimit = 16 * 1024;

static NSURL *WTLogURL(BOOL keyboard) {
    NSURL *base = keyboard ? WTContainerURL() :
        [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *directory = [base URLByAppendingPathComponent:@"WeTypeThemeDiagnostics" isDirectory:YES];
    return [directory URLByAppendingPathComponent:keyboard ? @"keyboard.txt" : @"app.txt" isDirectory:NO];
}

static NSString *WTLogUnavailableNotification(void) {
    return [WTReloadNotificationName() stringByAppendingString:@".diagnostic-write-failed"];
}

void WTStartDiagnostics(BOOL keyboard) {
    WTLogKeyboard = keyboard;
    WTLogQueue = dispatch_queue_create("com.wetype-theme.diagnostics", DISPATCH_QUEUE_SERIAL);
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

void WTLog(NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *event = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);

    os_log(OS_LOG_DEFAULT, "[WeTypeTheme %{public}@] %{public}@", WTVersion, event);
    if (!WTLogQueue) return;

    NSDate *time = [NSDate date];
    dispatch_async(WTLogQueue, ^{
        static NSISO8601DateFormatter *dateFormatter;
        if (!dateFormatter) dateFormatter = [NSISO8601DateFormatter new];
        NSString *line = [NSString stringWithFormat:@"%@ %@ pid=%d %@\n",
                          [dateFormatter stringFromDate:time], WTVersion, getpid(), event];
        NSData *entry = [line dataUsingEncoding:NSUTF8StringEncoding];
        NSURL *url = WTLogURL(WTLogKeyboard);
        NSError *error = nil;
        BOOL stored = NO;
        if (url && [NSFileManager.defaultManager createDirectoryAtURL:[url URLByDeletingLastPathComponent]
                      withIntermediateDirectories:YES attributes:nil error:&error]) {
            NSData *previous = [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:NULL];
            NSMutableData *records = [NSMutableData new];
            if (previous.length + entry.length <= WTLogLimit && previous.length) {
                [records appendData:previous];
            } else if (previous.length && entry.length < WTLogLimit) {
                const uint8_t *bytes = previous.bytes;
                NSUInteger start = previous.length - (WTLogLimit - entry.length);
                while (start < previous.length && bytes[start++] != '\n') {}
                [records appendData:[previous subdataWithRange:NSMakeRange(start, previous.length - start)]];
            }
            [records appendData:entry];
            stored = [records writeToURL:url options:NSDataWritingAtomic error:&error];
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
    });
}

#if WT_BUILD_APP
static NSString *WTLogContents(BOOL keyboard) {
    NSURL *url = WTLogURL(keyboard);
    if (!url) return @"共享容器不可用。";
    NSError *error = nil;
    NSString *contents = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:&error];
    return contents.length ? contents : [NSString stringWithFormat:@"暂无可读日志（%@ %ld）。",
                                           error.domain ?: @"空文件", (long)error.code];
}

void WTReadDiagnosticReport(void (^completion)(NSString *report)) {
    NSString *systemVersion = UIDevice.currentDevice.systemVersion;
    dispatch_async(WTLogQueue, ^{
        NSString *status = nil;
        NSDictionary *settings = WTReadSettingsWithStatus(&status);
        NSString *report = [NSString stringWithFormat:
            @"WeTypeTheme %@ · iOS %@\nApp Group %@ · %@\n设置读取 %@ · revision %@ · 启用 %@ · 圆角 %@ · 间距 %@\n\n主程序 wxkb\n%@\n\n键盘扩展 wxkb_plugin\n%@",
            WTVersion, systemVersion, WTResolvedAppGroup() ?: @"无", WTAppGroupResolutionStatus(), status, settings[WTRevision] ?: @"无",
            settings[WTEnabled], settings[WTRadius], settings[WTGap], WTLogContents(NO), WTLogContents(YES)];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(report); });
    });
}

@interface WTDiagnosticsViewController : UIViewController
@property(nonatomic, strong) UITextView *reportView;
@end

@implementation WTDiagnosticsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"诊断日志";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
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
        [self.reportView.topAnchor constraintEqualToAnchor:safeArea.topAnchor],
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
    __weak WTDiagnosticsViewController *weakSelf = self;
    WTReadDiagnosticReport(^(NSString *report) {
        weakSelf.reportView.text = report;
    });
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
