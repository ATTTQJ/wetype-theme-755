#import <UIKit/UIKit.h>

NSDictionary *WTPreviewGeometry(NSDictionary *source, NSString *panel, NSDictionary *settings);
UIColor *WTPreviewColor(NSDictionary *settings, NSString *panel, NSString *key, NSString *role, BOOL dark);

@interface WTPreviewKeyButton : UIButton
@property(nonatomic, copy) NSDictionary *surface;
@property(nonatomic, copy) NSDictionary *material;
@property(nonatomic, copy) NSString *keyID;
@property(nonatomic, copy) NSDictionary *legend;
@property(nonatomic, copy) NSDictionary *legendSettings;
@property(nonatomic, copy) NSString *nativeHint;
@property(nonatomic, weak) UIImageView *glyphView;
@property(nonatomic) BOOL legendsBlocked;
- (void)refreshLegend;
@property(nonatomic, copy) NSDictionary *motion;
@property(nonatomic) NSInteger glassMode;
@property(nonatomic, strong) NSNumber *customRadius;
@property(nonatomic) CGRect normalizedFrame;
@property(nonatomic) CGRect capInteractionBounds;
@property(nonatomic, copy) NSString *capGroup;
@property(nonatomic, copy) NSDictionary *shadowStyle;
@end

@interface WTKeyPreviewCanvas : UIView
// External header reference; the whole-keyboard shell leaves board coordinates unchanged.
@property(nonatomic, strong) UIView *regionHeader;
@property(nonatomic) CGFloat headerReduction;
@property(nonatomic, copy) NSDictionary *regionPanel;
@property(nonatomic, copy) NSDictionary *ambient;
@property(nonatomic, strong) UIColor *regionColor;
@property(nonatomic, readonly) NSArray<WTPreviewKeyButton *> *keyButtons;
@property(nonatomic) NSInteger glassMode;
@property(nonatomic) CGFloat radius;
@property(nonatomic) CGFloat gap;
@property(nonatomic) CGFloat letterCapScale;
@property(nonatomic) CGFloat functionCapScale;
@property(nonatomic) CGFloat spaceCapScale;
// Physical key IDs resolved against the current panel; absence follows group.
@property(nonatomic, copy) NSDictionary<NSString *, NSNumber *> *capOverrides;
@property(nonatomic, copy) NSDictionary *surface;
@property(nonatomic, copy) NSDictionary *material;
@property(nonatomic, strong) NSURL *imageDirectory;
@property(nonatomic, copy) NSArray *decorations;
@property(nonatomic, strong) NSNumber *selectedDecoration;
@end

@interface WTKeyAppearancePreviewPage : UIViewController
@property(nonatomic, copy) BOOL (^save)(NSDictionary *values);
@property(nonatomic, copy) NSArray<NSArray<NSString *> *> *modes;
@property(nonatomic, copy) NSDictionary *catalog;
@property(nonatomic, copy) NSDictionary *settings;
@property(nonatomic, copy) NSDictionary *display;
@property(nonatomic, copy) NSString *panel;
@property(nonatomic, strong) NSBundle *bundle;
@property(nonatomic, strong) UIButton *modeButton;
@property(nonatomic, strong) UISegmentedControl *pressState;
@property(nonatomic, copy) NSString *selectedKey;
@property(nonatomic, strong) UISegmentedControl *appearance;
@property(nonatomic, strong) UILabel *status;
@property(nonatomic, strong) WTKeyPreviewCanvas *canvas;
@property(nonatomic, strong) NSLayoutConstraint *canvasHeight;
@property(nonatomic, strong) UIStackView *contentStack;
- (void)renderPanel;
- (void)updatePreviewChromeWithRegions:(NSDictionary *)regions activeCandidates:(BOOL)active;
- (void)selectKey:(WTPreviewKeyButton *)button;
@end
