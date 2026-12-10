#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

@class UIView, UIViewController;

FOUNDATION_EXPORT NSString *const WTKeyLayouts;
FOUNDATION_EXPORT NSString *const WTKeyReplacementText;
NSDictionary *WTValidatedKeyLayouts(id value);
NSDictionary *WTValidatedKeyReplacementText(id value);
CGRect WTKeyLayoutRect(id value);
NSArray<NSNumber *> *WTKeyLayoutRectValues(CGRect rect);
BOOL WTKeyLayoutSetEditing(BOOL editing, NSString *bundle);
BOOL WTKeyLayoutIsEditing(NSString *bundle);
NSString *WTKeyLayoutNotification(void);
NSDictionary *WTKeyLayoutSelection(void);
void WTKeyLayoutPublishSelection(NSString *panel, NSString *key, NSString *caption);
void WTInstallKeyLayoutEditor(void);
void WTUpdateKeyLayoutEditor(UIViewController *controller, UIView *input, NSDictionary *settings, BOOL editing);
void WTCloseKeyLayoutEditor(void);
