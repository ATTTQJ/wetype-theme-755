#import <UIKit/UIKit.h>

// Stored modes are off (absent), regular (1), clear (2).
NSInteger WTKeyGlassMode(NSDictionary *glass, NSString *slot);
BOOL WTSystemGlassAvailable(void);
CALayer *WTUpdateGlass(UIView *host, NSInteger mode, CGRect frame, CGFloat radius, CALayer *backdrop);
