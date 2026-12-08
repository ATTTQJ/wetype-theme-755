#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSString *const WTEnabled;
FOUNDATION_EXPORT NSString *const WTPalette;
FOUNDATION_EXPORT NSString *const WTRadius;
FOUNDATION_EXPORT NSString *const WTGap;
FOUNDATION_EXPORT NSString *const WTFont;
FOUNDATION_EXPORT NSString *const WTIcons;
FOUNDATION_EXPORT NSString *const WTAutoReload;
FOUNDATION_EXPORT NSString *const WTCustomColors;
FOUNDATION_EXPORT NSString *const WTFontAsset;
FOUNDATION_EXPORT NSString *const WTIconAssets;
FOUNDATION_EXPORT CFStringRef const WTReloadNotification;

FOUNDATION_EXPORT NSDictionary *WTDefaults(void);
FOUNDATION_EXPORT NSDictionary *WTReadSettings(void);
FOUNDATION_EXPORT BOOL WTStoreAvailable(void);
FOUNDATION_EXPORT BOOL WTSaveSettings(NSDictionary *settings, NSError **error);
FOUNDATION_EXPORT NSURL *WTContainerURL(void);
FOUNDATION_EXPORT void WTRequestReload(void);
FOUNDATION_EXPORT UIColor *WTKeyColor(NSInteger palette, BOOL dark, BOOL functionKey, BOOL pressed);
FOUNDATION_EXPORT UIColor *WTIconColor(NSInteger palette, BOOL dark);
FOUNDATION_EXPORT UIFont *WTFontWithChoice(UIFont *font, NSInteger choice);
FOUNDATION_EXPORT UIColor *WTThemeColor(NSDictionary *settings, BOOL dark, NSString *role);
FOUNDATION_EXPORT UIFont *WTThemeFont(NSDictionary *settings, UIFont *base);
FOUNDATION_EXPORT UIImage *WTThemeImage(NSDictionary *settings, NSString *slot);
FOUNDATION_EXPORT NSDictionary *WTImportThemeAsset(NSURL *source, BOOL font, NSError **error);
FOUNDATION_EXPORT NSArray<NSArray<NSString *> *> *WTIconSlots(void);
FOUNDATION_EXPORT NSString *WTAcknowledgementName(NSString *revision);
FOUNDATION_EXPORT NSString *const WTRevision;
FOUNDATION_EXPORT NSString *const WTLiveApply;
FOUNDATION_EXPORT NSURL *WTSettingsURL(void);
FOUNDATION_EXPORT UITableViewController *WTDetailsController(BOOL icons, NSDictionary *settings,
                                                           BOOL (^save)(NSDictionary *values));
FOUNDATION_EXPORT void WTInstallAppEntry(void);
FOUNDATION_EXPORT void WTInstallKeyboardTheme(void);

FOUNDATION_EXPORT IMP WTReplaceMethod(Class type, SEL selector, IMP replacement,
                                      char returnType, unsigned int arguments);
FOUNDATION_EXPORT id WTObject(id object, SEL selector);
