#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSString *const WTEnabled;
FOUNDATION_EXPORT NSString *const WTPalette;
FOUNDATION_EXPORT NSString *const WTRadius;
FOUNDATION_EXPORT NSString *const WTGap;
FOUNDATION_EXPORT NSString *const WTFont;
FOUNDATION_EXPORT NSString *const WTIcons;

FOUNDATION_EXPORT NSDictionary<NSString *, NSNumber *> *WTDefaults(void);
FOUNDATION_EXPORT NSDictionary<NSString *, NSNumber *> *WTReadSettings(void);
FOUNDATION_EXPORT BOOL WTStoreAvailable(void);
FOUNDATION_EXPORT BOOL WTSaveSettings(NSDictionary *settings, NSError **error);
FOUNDATION_EXPORT UIColor *WTKeyColor(NSInteger palette, BOOL dark, BOOL functionKey, BOOL pressed);
FOUNDATION_EXPORT UIColor *WTIconColor(NSInteger palette, BOOL dark);
FOUNDATION_EXPORT UIFont *WTFontWithChoice(UIFont *font, NSInteger choice);
FOUNDATION_EXPORT void WTInstallAppEntry(void);
FOUNDATION_EXPORT void WTInstallKeyboardTheme(void);

FOUNDATION_EXPORT IMP WTReplaceMethod(Class type, SEL selector, IMP replacement,
                                      char returnType, unsigned int arguments);
FOUNDATION_EXPORT id WTObject(id object, SEL selector);
