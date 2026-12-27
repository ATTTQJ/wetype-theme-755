#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

@class UIView, UIViewController, UIButton, CALayer;

FOUNDATION_EXPORT NSString *const WTKeyLayouts;
FOUNDATION_EXPORT NSString *const WTKeyHitAreas;
FOUNDATION_EXPORT NSString *const WTKeyRemovals;
NSDictionary *WTValidatedRemovals(id value);
NSDictionary *WTLocalRemovals(NSDictionary *stored, NSArray<NSString *> *keys);
NSDictionary<NSString *, NSValue *> *WTVisibleKeyGeometry(CGRect bounds, NSString *identifier,
    NSDictionary<NSString *, NSValue *> *native, NSDictionary *layout, NSDictionary *linked,
    NSArray<NSDictionary *> *swaps, NSDictionary *requiredSwap, NSMutableDictionary *frameSources,
    NSMutableDictionary *colorSources, NSDictionary *removed);
NSDictionary *WTValidatedHitAreas(id value);
CGRect WTKeyTouchFrame(CGRect frame, NSArray *area);
NSString *WTLiveKey(NSString *stored, NSArray<NSString *> *keys);
NSDictionary *WTLocalKeyMap(NSDictionary *stored, NSArray<NSString *> *keys);
// Resolve one value without allocating a complete translated map.
id WTLocalKeyValue(NSDictionary *stored, NSString *key, NSArray<NSString *> *keys);
// Visual keycap only; its native frame and independent hit region never change.
CGRect WTKeyCapRect(CGRect rect, CGFloat gap, CGFloat percent);
CGRect WTKeyCapRectInCell(CGRect rect, CGFloat gap, CGFloat percent, CGRect cell);
// Non-overlapping render cells, independent of the original layout or hit areas.
NSDictionary<NSString *, NSValue *> *WTKeyCapCells(NSDictionary<NSString *, NSValue *> *frames, CGRect board);
NSInteger WTLayoutKeyCapScale(UIView *key, NSDictionary *settings);
CGRect WTLayoutKeyCapCell(UIView *key);
CGRect WTKeyCapLayerRect(UIView *key, CALayer *layer, NSDictionary *settings);
CGRect WTLayoutScale(CGRect rect, CGRect bounds);
CGRect WTLayoutNormalize(CGRect frame, CGRect bounds);
CGRect WTCanonicalCatalogFrame(CGRect target, CGRect native, CGRect bounds);
NSDictionary<NSString *, NSValue *> *WTResolveKeyGeometry(CGRect bounds, NSString *identifier,
    NSDictionary<NSString *, NSValue *> *native, NSDictionary *layout, NSDictionary *linked,
    NSArray<NSDictionary *> *swaps, NSDictionary *requiredSwap, NSMutableDictionary *frameSources, NSMutableDictionary *colorSources);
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
NSString *WTLegendStorageKey(NSDictionary *entries, NSString *key);
NSNumber *WTKeyRadiusOverride(NSDictionary *keys, NSString *key);
NSNumber *WTLayoutKeyRadius(UIView *view);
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
NSNumber *WTPreviewNativeHintFlags(void);
// Tiny per-aspect fingerprints. No logo caption text or icon pixels in the signature.
NSDictionary *WTPreviewToolbarSignature(NSDictionary *settings, NSString *slot, BOOL dark);
NSString *WTPreviewToolbarObservedSlot(UIButton *button);
NSDictionary *WTPreviewToolbarObservedAppearance(UIButton *button, NSString *slot, UIView *outer);
void WTFlushPreviewCatalogOnHide(void);
void WTTrimPreviewCatalogCache(void);
void WTKeyPublishAppearanceCatalog(NSString *panel, NSDictionary *keys, NSDictionary *colors,
                                   NSDictionary *frames, CGFloat aspect, NSDictionary *native, CGSize size,
                                   NSDictionary<NSString *, NSNumber *> *hintVisibility, NSDictionary *chrome);
UIView *WTKeyColorSource(UIView *key);
NSString *WTKeyIndividualColorKey(UIView *key, NSDictionary *colors, BOOL dark, NSString *role);
void WTDecorateLayoutKey(UIView *key);
BOOL WTKeyContentHidden(UIView *key);
void WTLayoutKeyContentChanged(UIView *key, BOOL hidden);
BOOL WTHasCustomKeyShadow(UIView *key);
void WTInstallKeyLayoutEditor(void);
void WTUpdateKeyLayoutEditor(UIViewController *controller, UIView *input, NSDictionary *settings, BOOL editing);
void WTCloseKeyLayoutEditor(void);
void WTRefreshPanels(UIView *view);
UIViewController *WTLayoutActionPicker(NSDictionary *selection);
UIViewController *WTKeyAppearancePreview(BOOL (^save)(NSDictionary *values));
UIViewController *WTSkinLibraryController(BOOL (^apply)(NSDictionary *values));
BOOL WTPageUsesEmbeddedKeyboardPreview(UIViewController *page);
UIViewController *WTLayoutShadowSettings(NSDictionary *selection, BOOL (^save)(NSDictionary *values));
UIViewController *WTIndividualKeySettings(NSDictionary *selection, BOOL (^save)(NSDictionary *values));
