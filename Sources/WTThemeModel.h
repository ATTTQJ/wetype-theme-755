#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString *const WTEnabled;
FOUNDATION_EXPORT NSString *const WTPalette;
enum { WTPaletteOriginal = 3, WTPaletteMatte = 4 };
FOUNDATION_EXPORT NSString *const WTRadius;
FOUNDATION_EXPORT NSString *const WTGap;
// Legacy 0.5.2 settings field; all three groups inherit it during migration.
FOUNDATION_EXPORT NSString *const WTKeyCapScale;
FOUNDATION_EXPORT NSString *const WTLetterKeyCapScale;
FOUNDATION_EXPORT NSString *const WTFunctionKeyCapScale;
FOUNDATION_EXPORT NSString *const WTSpaceKeyCapScale;
FOUNDATION_EXPORT NSString *const WTKeyCapOverrides;
enum { WTIdleOffsetLimit = 12 };
FOUNDATION_EXPORT BOOL WTValidIdleToolsMetrics(NSDictionary *metrics);
FOUNDATION_EXPORT BOOL WTValidKeyCapScale(id value);
FOUNDATION_EXPORT BOOL WTKeyCapSizingActive(NSDictionary *settings);
FOUNDATION_EXPORT NSString *WTKeyCapGroupForKey(NSString *panel, NSString *key);
FOUNDATION_EXPORT NSInteger WTKeyCapScaleForKey(NSDictionary *settings, NSString *panel, NSString *key, NSArray<NSString *> *liveKeys);
FOUNDATION_EXPORT NSDictionary *WTKeyCapOverridesEditing(NSDictionary *overrides, NSString *panel, NSArray<NSString *> *liveKeys, NSArray<NSString *> *selectedKeys, NSNumber *scale);
FOUNDATION_EXPORT BOOL WTValidKeyCapOverrides(id value);
// Strict migration for older portable skin archives and draft records.
FOUNDATION_EXPORT BOOL WTMigrateKeyCapStyle(NSMutableDictionary *style);
FOUNDATION_EXPORT NSString *const WTFont;
FOUNDATION_EXPORT NSString *const WTAutoReload;
FOUNDATION_EXPORT NSString *const WTExpandClipboard;
FOUNDATION_EXPORT NSString *const WTCustomColors;
FOUNDATION_EXPORT NSString *const WTSkinSurfaces;
FOUNDATION_EXPORT NSString *const WTSkinMaterials;
FOUNDATION_EXPORT NSString *const WTSkinLegends;
FOUNDATION_EXPORT NSString *const WTSkinRegions;
FOUNDATION_EXPORT NSString *const WTSkinAmbient;
FOUNDATION_EXPORT NSString *const WTAudioGroups;
FOUNDATION_EXPORT NSArray<NSString *> *WTStarterWords(void);
FOUNDATION_EXPORT NSArray<NSString *> *WTClickGroups(void);
FOUNDATION_EXPORT NSString *WTClickGroupForKey(NSString *key);
FOUNDATION_EXPORT NSDictionary *WTRegionMetrics(NSString *region);
// Local behavior remains in the full settings record for backwards compatibility.
// Portable skins own only appearance; reject malformed legacy regions before dropping behavior.
FOUNDATION_EXPORT NSDictionary *WTVisualRegions(id regions);
FOUNDATION_EXPORT NSDictionary *WTRegionsKeepingLocalBehavior(NSDictionary *visual, NSDictionary *local);
FOUNDATION_EXPORT BOOL WTMigrateSkinRegionStyle(NSMutableDictionary *style);
FOUNDATION_EXPORT BOOL WTValidTopGapLimit(id value);
FOUNDATION_EXPORT BOOL WTValidLegendText(id value);
FOUNDATION_EXPORT NSString *const WTSkinLayers;
FOUNDATION_EXPORT NSString *const WTSkinGlass;
FOUNDATION_EXPORT NSString *const WTSkinMotion;
FOUNDATION_EXPORT BOOL WTValidSkinMotion(id motion);
enum { WTSkinLayerLimit = 12 };
FOUNDATION_EXPORT NSString *WTLayerSlot(NSString *panel, BOOL dark);
FOUNDATION_EXPORT NSSet<NSString *> *WTLayerImageNames(NSDictionary *settings);
FOUNDATION_EXPORT NSString *const WTFontAsset;
FOUNDATION_EXPORT NSString *const WTIconAssets;
FOUNDATION_EXPORT NSString *const WTAudioAsset;
FOUNDATION_EXPORT NSString *const WTReturnMode;
FOUNDATION_EXPORT NSString *const WTReturnText;
typedef NS_ENUM(NSInteger, WTReturnStyle) {
    WTReturnOriginal, WTReturnCustomText, WTReturnCustomImage
};
FOUNDATION_EXPORT NSString *const WTReturnStatesKey;
FOUNDATION_EXPORT NSString *const WTCandidateBackgroundVisible;
FOUNDATION_EXPORT NSString *const WTToolbarBackgroundVisible;
FOUNDATION_EXPORT NSString *const WTIdleToolsVisible;
FOUNDATION_EXPORT NSString *const WTIdleToolsTapAction;
FOUNDATION_EXPORT NSString *const WTIdleToolsSwipeAction;
FOUNDATION_EXPORT NSString *const WTIdleToolsFollowIcon;
// Entries are [stable action ID, localized title, SF Symbol, known native UI getter or empty].
FOUNDATION_EXPORT NSArray<NSArray<NSString *> *> *WTIdleShortcutDefinitions(void);
FOUNDATION_EXPORT BOOL WTValidIdleShortcutAction(id action);
FOUNDATION_EXPORT NSString *WTIdleShortcutAction(NSDictionary *settings, BOOL swipe);
FOUNDATION_EXPORT NSString *WTIdleShortcutSymbol(NSDictionary *settings);
FOUNDATION_EXPORT NSString *const WTFontLibrary;
FOUNDATION_EXPORT NSString *const WTAudioLibrary;
FOUNDATION_EXPORT NSString *const WTVersion;
FOUNDATION_EXPORT NSString *const WTRevision;
FOUNDATION_EXPORT NSString *const WTLiveApply;
FOUNDATION_EXPORT NSDictionary *WTDefaults(void);
FOUNDATION_EXPORT NSDictionary *WTValidatedSettings(NSDictionary *saved);
FOUNDATION_EXPORT BOOL WTValidCaption(id text);
FOUNDATION_EXPORT BOOL WTValidColorComponents(id value);
