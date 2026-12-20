#import <Foundation/Foundation.h>

// Returns only the requested list from one complete, still-current file snapshot.
FOUNDATION_EXPORT id WTReadNativeKeyboardList(NSString *path, id (^decodeList)(NSData *data));

FOUNDATION_EXPORT NSData *WTReadNativeSnapshot(NSURL *file);

// Only an unchanged first write by the keyboard may be replaced on recovery.
FOUNDATION_EXPORT void WTMarkKeyboardBootstrap(NSURL *file);
FOUNDATION_EXPORT BOOL WTMatchesKeyboardBootstrap(NSURL *file);
