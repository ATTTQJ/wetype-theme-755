#import "WTKeyAppearancePreview.h"
#import "WTSkinDocument.h"

void WTSkinMessage(UIViewController *page, NSString *title, NSString *message);
NSArray *WTSkinRGBA(UIColor *color);
UIButton *WTSkinButton(NSString *title, id target, SEL action);
UIStackView *WTSkinRow(NSArray *items);
UISlider *WTSkinSlider(void);
// Labels remain live; the separate input button never intercepts the slider's drag.
UIStackView *WTSkinNumberRow(UIViewController *page, UIStackView *row, UISlider *slider);
void WTSkinNumberSpec(UISlider *slider, NSString *unit, NSString *defaultText, float step);
BOOL WTSkinPreviewTick(UISlider *slider);


@interface WTSkinLayerEditor : WTKeyAppearancePreviewPage
@property(nonatomic, strong) WTSkinDocument *document;
@property(nonatomic, weak) WTKeyAppearancePreviewPage *parentEditor;
@end

@interface WTSkinLayoutEditor : WTKeyAppearancePreviewPage
@property(nonatomic, strong) WTSkinDocument *document;
@property(nonatomic, weak) WTKeyAppearancePreviewPage *parentEditor;
@property(nonatomic, copy) NSArray<NSString *> *initialKeys;
@end

@interface WTSkinLegendEditor : WTKeyAppearancePreviewPage
@property(nonatomic, strong) WTSkinDocument *document;
@property(nonatomic, weak) WTKeyAppearancePreviewPage *parentEditor;
@property(nonatomic, copy) NSArray<NSString *> *initialKeys;
@end

@interface WTSkinAmbientEditor : WTKeyAppearancePreviewPage
@property(nonatomic, strong) WTSkinDocument *document;
@property(nonatomic, weak) WTKeyAppearancePreviewPage *parentEditor;
@end

@interface WTSkinRegionEditor : WTKeyAppearancePreviewPage
@property(nonatomic, strong) WTSkinDocument *document;
@property(nonatomic, weak) WTKeyAppearancePreviewPage *parentEditor;
@end

@interface WTSkinMotionEditor : WTKeyAppearancePreviewPage
@property(nonatomic, strong) WTSkinDocument *document;
@property(nonatomic, weak) WTKeyAppearancePreviewPage *parentEditor;
@end
