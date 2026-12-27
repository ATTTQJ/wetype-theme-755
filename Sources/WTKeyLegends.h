#import <UIKit/UIKit.h>

typedef NS_OPTIONS(NSUInteger, WTLegendMask) {
    WTLegendMain = 1, WTLegendHint = 2
};

// Only cover native labels for which the skin provides a visible replacement or
// explicitly requests hiding. Never change the underlying input item.
WTLegendMask WTUpdateKeyLegends(UIView *host, CGRect frame, NSDictionary *legend, NSDictionary *settings,
                                 NSString *main, NSString *hint, UIColor *tint, BOOL dark);
void WTSetLegendsHidden(UIView *host, BOOL hidden);
NSDictionary *WTLegendDefaults(NSString *role);
