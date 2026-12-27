#import <UIKit/UIKit.h>
#import "WTCaptionFont.h"
#import "WTThemeModel.h"
#import "WTAssetStore.h"
#import "WTLog.h"

FOUNDATION_EXPORT NSString *WTReloadNotificationName(void);

FOUNDATION_EXPORT NSDictionary *WTReadSettings(void);
FOUNDATION_EXPORT NSDictionary *WTReadSettingsWithStatus(NSString **status);
FOUNDATION_EXPORT void WTStartDiagnostics(BOOL keyboard);
FOUNDATION_EXPORT BOOL WTDetailedDiagnosticsEnabled(void);
FOUNDATION_EXPORT void WTTrace(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
FOUNDATION_EXPORT void WTInstallNativeDiagnostics(BOOL keyboard);
FOUNDATION_EXPORT void WTTraceNativeSettings(NSString *event);
FOUNDATION_EXPORT NSString *WTNativeSettingsDiagnosticSummary(void);
FOUNDATION_EXPORT void WTFlushDiagnostics(void);
FOUNDATION_EXPORT void WTReadDiagnosticReport(void (^completion)(NSString *report));
FOUNDATION_EXPORT UIViewController *WTDiagnosticsController(void);
FOUNDATION_EXPORT UITableViewController *WTBackupController(NSDictionary *settings, BOOL (^save)(NSDictionary *values));
FOUNDATION_EXPORT BOOL WTStoreAvailable(void);
FOUNDATION_EXPORT BOOL WTSaveSettings(NSDictionary *settings, NSError **error);
FOUNDATION_EXPORT uint32_t WTRequestReload(void);
FOUNDATION_EXPORT UIColor *WTKeyColor(NSInteger palette, BOOL dark, BOOL functionKey, BOOL pressed);
FOUNDATION_EXPORT UIColor *WTIconColor(NSInteger palette, BOOL dark);
FOUNDATION_EXPORT UIFont *WTFontWithChoice(UIFont *font, NSInteger choice);
FOUNDATION_EXPORT UIColor *WTThemeColor(NSDictionary *settings, BOOL dark, NSString *role);
FOUNDATION_EXPORT UIColor *WTElementColor(NSDictionary *settings, BOOL dark, NSString *element, NSString *role);
FOUNDATION_EXPORT NSNumber *WTElementMetric(NSDictionary *settings, NSString *element, NSString *metric);
FOUNDATION_EXPORT NSInteger WTMetricMinimum(NSString *metric);
FOUNDATION_EXPORT NSInteger WTMetricMaximum(NSString *metric);
FOUNDATION_EXPORT NSNumber *WTDefaultMetric(NSString *element, NSString *metric);
FOUNDATION_EXPORT NSString *WTMetricSummary(NSDictionary *settings, NSString *element, NSString *metric);
FOUNDATION_EXPORT void WTObserveAppearance(NSString *element, NSDictionary<NSString *, NSNumber *> *metrics, NSString *title);
FOUNDATION_EXPORT NSArray<NSArray<NSString *> *> *WTObservedToolbarTools(void);
// Only static toolbar/control captions, never typed content or clipboard data.
FOUNDATION_EXPORT void WTObserveIdleShortcutTools(NSDictionary<NSString *, NSString *> *titles);
FOUNDATION_EXPORT NSArray<NSArray<NSString *> *> *WTIdleShortcutChoices(void);
FOUNDATION_EXPORT NSString *WTIdleShortcutTitle(NSString *action);
FOUNDATION_EXPORT NSString *WTElementColorKey(BOOL dark, NSString *element, NSString *role);
FOUNDATION_EXPORT UIColor *WTColorFromComponents(id value);
FOUNDATION_EXPORT UITableViewController *WTColorController(NSString *title, NSString *key, UIColor *initial,
    NSDictionary *settings, BOOL (^save)(NSDictionary *values));
FOUNDATION_EXPORT UITableViewController *WTColorControllerWithStorage(NSString *title, NSString *key, UIColor *initial,
    NSDictionary *settings, NSArray *(^read)(NSDictionary *), void (^write)(NSMutableDictionary *, NSArray *),
    BOOL (^save)(NSDictionary *values));
FOUNDATION_EXPORT NSArray<NSArray<NSString *> *> *WTReturnStates(void);
FOUNDATION_EXPORT NSString *WTReturnStateForTitle(NSString *title);
FOUNDATION_EXPORT NSDictionary *WTReturnPreferences(NSDictionary *settings, NSString *state);
FOUNDATION_EXPORT NSString *WTReturnIconSlot(NSDictionary *settings, NSString *state);
FOUNDATION_EXPORT void WTEditMetric(UIViewController *host, NSString *title, NSString *metric, NSNumber *current,
                                   NSNumber *defaultValue, void (^save)(NSNumber *value));
FOUNDATION_EXPORT UITableViewController *WTContentSettingsController(NSString *page, NSDictionary *values,
                                                                     BOOL (^save)(NSDictionary *values));
FOUNDATION_EXPORT UITableViewController *WTElementSettingsController(NSString *category, NSDictionary *settings,
                                                                  BOOL (^save)(NSDictionary *values));
FOUNDATION_EXPORT UITableViewController *WTElementDetailController(NSString *category, NSString *element, NSString *title,
    NSDictionary *settings, BOOL (^save)(NSDictionary *values));
FOUNDATION_EXPORT UIFont *WTThemeFont(NSDictionary *settings, UIFont *base);
FOUNDATION_EXPORT NSUInteger WTThemeFontGeneration(void);
FOUNDATION_EXPORT UIFont *WTThemeCaptionFont(NSDictionary *settings, NSString *styleKey, UIFont *base);
FOUNDATION_EXPORT UIImage *WTThemeImage(NSDictionary *settings, NSString *slot);
FOUNDATION_EXPORT NSUInteger WTImageByteCost(UIImage *image);
FOUNDATION_EXPORT void WTPurgeAssetCaches(void);
FOUNDATION_EXPORT void WTPurgeKeyboardThemeCaches(void);
FOUNDATION_EXPORT NSArray<NSDictionary *> *WTAssetLibrary(NSDictionary *settings, WTAssetKind kind);
FOUNDATION_EXPORT UITableViewController *WTAssetSettingsController(WTAssetKind kind, NSDictionary *settings,
    BOOL (^save)(NSDictionary *values));
FOUNDATION_EXPORT BOOL WTPreviewClickSound(NSDictionary *asset);
FOUNDATION_EXPORT void WTPrepareClickSounds(NSDictionary *settings);
FOUNDATION_EXPORT BOOL WTUsesClickGroups(void);
FOUNDATION_EXPORT void WTNoteClickKey(UIView *view, NSString *key, BOOL down);
FOUNDATION_EXPORT void WTInstallClickSound(void);
FOUNDATION_EXPORT NSArray<NSArray<NSString *> *> *WTIconSlots(void);
FOUNDATION_EXPORT NSString *WTAcknowledgementName(NSString *revision);
FOUNDATION_EXPORT NSURL *WTSettingsURL(void);
FOUNDATION_EXPORT UITableViewController *WTDetailsController(NSString *category, NSDictionary *settings,
                                                           BOOL (^save)(NSDictionary *values));
FOUNDATION_EXPORT void WTInstallAppEntry(void);
FOUNDATION_EXPORT void WTInstallKeyboardTheme(void);

FOUNDATION_EXPORT IMP WTReplaceMethod(Class type, SEL selector, IMP replacement,
                                      char returnType, unsigned int arguments);
FOUNDATION_EXPORT id WTObject(id object, SEL selector);
