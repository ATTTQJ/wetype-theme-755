#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString *const WTOriginalAppGroup;
NSArray<NSString *> *WTDeclaredAppGroups(NSURL *executable);
NSString *WTSelectAppGroup(NSArray<NSArray<NSString *> *> *targetGroups, NSString *hostConfiguredGroup);
NSString *WTResolvedAppGroup(void);
NSString *WTAppGroupResolutionStatus(void);
NSURL *WTSharedDirectory(NSURL *group, BOOL transfer, NSError **error);
BOOL WTInstallAppGroupCompatibility(BOOL usesTransferContainer);
