#import <UIKit/UIKit.h>

CALayer *WTUpdateSkinSurface(CALayer *host, NSDictionary *spec, CGRect frame, CGFloat radius, NSURL *directory);
void WTPurgeSkinImages(void);
void WTTrimSkinRendersOnHide(void);
void WTUpdateSkinMaterial(CALayer *host, NSDictionary *spec, CGRect frame, CGFloat radius, CALayer *underlay);

// Decoration only. No views or gesture recognizers in the keyboard extension.
void WTUpdateSkinLayers(CALayer *host, NSArray *items, NSURL *directory, NSInteger selection);
NSInteger WTSkinLayerAtPoint(CALayer *host, CGPoint point, NSInteger preferred);

CGRect WTRegionRect(CGRect bounds, NSDictionary *spec, BOOL panel);
UIColor *WTRegionColor(NSDictionary *spec, BOOL dark, NSString *role);
void WTRegionBorder(CALayer *host, NSDictionary *spec, BOOL dark, CGRect frame, CGFloat radius, CALayer *base);

BOOL WTAmbientAllowed(void);
void WTUpdateAmbient(CALayer *host, NSDictionary *spec, CGRect frame, CGFloat radius, CALayer *base);
void WTStopAmbient(CALayer *host);
