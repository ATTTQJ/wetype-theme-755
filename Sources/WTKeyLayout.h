#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

@class UIView, UIViewController;

FOUNDATION_EXPORT NSString *const WTKeyLayouts;
FOUNDATION_EXPORT NSString *const WTKeyReplacementText;
FOUNDATION_EXPORT NSString *const WTLinkedKeyLayouts;
FOUNDATION_EXPORT NSString *const WTKeyAppearance;
FOUNDATION_EXPORT NSString *const WTKeySwaps;
FOUNDATION_EXPORT NSString *const WTKeyColorMode;
FOUNDATION_EXPORT NSString *const WTKeyShadowMode;
FOUNDATION_EXPORT NSString *const WTGlobalKeyShadow;
NSDictionary *WTValidatedKeyLayouts(id value);
NSDictionary *WTValidatedKeyReplacementText(id value);
NSDictionary *WTValidatedLinkedKeyLayouts(id value);
NSDictionary *WTValidatedKeyAppearance(id value);
NSDictionary *WTValidatedShadow(id value);
NSArray<NSDictionary *> *WTValidatedKeySwaps(id value);
NSString *WTKeySwapRole(NSString *key);
NSDictionary<NSString *, NSString *> *WTQWERTYKeyRoles(NSArray<NSString *> *keys);
NSArray<NSString *> *WTKeySwapPair(NSDictionary *swap, NSString *panel, NSArray<NSString *> *keys,
                                   NSDictionary<NSString *, NSString *> *roles);
NSString *WTIndividualKeyColorKey(NSString *panel, NSString *key, BOOL dark, NSString *role);
NSString *WTResourceKeyID(NSString *key);
NSString *WTIndividualKeyColorStorageKey(NSDictionary *colors, NSString *panel, NSString *key, BOOL dark, NSString *role);
NSString *WTResolvedKeyColorKey(NSDictionary *colors, NSString *panel, NSString *key, BOOL dark, NSString *role);
NSString *WTKeyShadowStorageKey(NSDictionary *keys, NSString *key);
NSString *WTKeyFunctionSlot(NSString *key);
NSString *WTPanelFunctionSlot(NSString *panel, NSString *key);
NSString *WTKeyPanelIdentifier(UIView *key);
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
NSDictionary *WTKeyAppearanceCatalog(void);
void WTKeyPublishAppearanceCatalog(NSString *panel, NSDictionary *keys, NSDictionary *colors,
                                   NSDictionary *frames, CGFloat aspect);
UIView *WTKeyColorSource(UIView *key);
NSString *WTKeyIndividualColorKey(UIView *key, NSDictionary *colors, BOOL dark, NSString *role);
void WTDecorateLayoutKey(UIView *key);
BOOL WTHasCustomKeyShadow(UIView *key);
void WTInstallKeyLayoutEditor(void);
void WTUpdateKeyLayoutEditor(UIViewController *controller, UIView *input, NSDictionary *settings, BOOL editing);
void WTCloseKeyLayoutEditor(void);
UIViewController *WTLayoutActionPicker(NSDictionary *selection);
UIViewController *WTKeyAppearancePreview(BOOL (^save)(NSDictionary *values));
BOOL WTPageUsesEmbeddedKeyboardPreview(UIViewController *page);
UIViewController *WTLayoutShadowSettings(NSDictionary *selection, BOOL (^save)(NSDictionary *values));
UIViewController *WTIndividualKeySettings(NSDictionary *selection, BOOL (^save)(NSDictionary *values));
