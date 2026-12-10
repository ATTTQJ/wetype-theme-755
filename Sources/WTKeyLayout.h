#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

@class UIView, UIViewController;

FOUNDATION_EXPORT NSString *const WTKeyLayouts;
FOUNDATION_EXPORT NSString *const WTKeyReplacementText;
FOUNDATION_EXPORT NSString *const WTLinkedKeyLayouts;
FOUNDATION_EXPORT NSString *const WTKeyAppearance;
NSDictionary *WTValidatedKeyLayouts(id value);
NSDictionary *WTValidatedKeyReplacementText(id value);
NSDictionary *WTValidatedLinkedKeyLayouts(id value);
NSDictionary *WTValidatedKeyAppearance(id value);
NSString *WTLinkedKeyName(NSString *identifier);
BOOL WTKeyOverlapAllowed(CGRect first, CGRect second, CGRect nativeFirst, CGRect nativeSecond);
CGRect WTKeyLayoutRect(id value);
NSArray<NSNumber *> *WTKeyLayoutRectValues(CGRect rect);
BOOL WTKeyLayoutSetEditing(BOOL editing, NSString *bundle);
BOOL WTKeyLayoutIsEditing(NSString *bundle);
NSString *WTKeyLayoutNotification(void);
NSDictionary *WTKeyLayoutSelection(void);
void WTKeyLayoutPublishSelection(NSString *panel, NSString *key, NSString *caption);
NSDictionary<NSString *, NSString *> *WTKeyLayoutCatalog(void);
void WTKeyLayoutPublishCatalog(NSDictionary<NSString *, NSString *> *keys);
void WTDecorateLayoutKey(UIView *key);
BOOL WTHasCustomKeyShadow(UIView *key);
void WTInstallKeyLayoutEditor(void);
void WTUpdateKeyLayoutEditor(UIViewController *controller, UIView *input, NSDictionary *settings, BOOL editing);
void WTCloseKeyLayoutEditor(void);
UIViewController *WTLayoutActionPicker(NSDictionary *selection);
UIViewController *WTKeyShadowPicker(void);
UIViewController *WTLayoutShadowSettings(NSDictionary *selection);
