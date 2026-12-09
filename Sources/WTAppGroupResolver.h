#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString *const WTOriginalAppGroup;
NSArray<NSString *> *WTDeclaredAppGroups(NSURL *executable);
NSString *WTSelectAppGroup(NSArray<NSString *> *main, NSArray<NSString *> *keyboard, NSString *preferred);
NSString *WTResolvedAppGroup(void);
NSString *WTAppGroupResolutionStatus(void);
BOOL WTInstallAppGroupCompatibility(void);
