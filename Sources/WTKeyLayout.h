#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSString *const WTKeyLayouts;
NSDictionary *WTValidatedKeyLayouts(id value);
CGRect WTKeyLayoutRect(id value);
NSArray<NSNumber *> *WTKeyLayoutRectValues(CGRect rect);
BOOL WTKeyLayoutSetEditing(BOOL editing, NSString *bundle);
BOOL WTKeyLayoutIsEditing(NSString *bundle);
NSString *WTKeyLayoutNotification(void);
void WTInstallKeyLayoutEditor(void);
void WTUpdateKeyLayoutEditor(UIViewController *controller, UIView *input, NSDictionary *settings, BOOL editing);
void WTCloseKeyLayoutEditor(void);
