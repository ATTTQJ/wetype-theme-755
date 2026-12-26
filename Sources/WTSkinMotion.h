#import <UIKit/UIKit.h>

// Call on the main thread. Only the leading edge of a press starts a short animation.
void WTKeyMotionHighlight(UIView *key, NSDictionary *motion, BOOL down);
void WTPlayKeyMotion(UIView *key, NSDictionary *motion);
void WTStopAllKeyMotion(void);
