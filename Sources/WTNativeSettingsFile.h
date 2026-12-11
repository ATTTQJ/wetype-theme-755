#import <Foundation/Foundation.h>

// Returns only the requested list from one complete, still-current file snapshot.
FOUNDATION_EXPORT id WTReadNativeKeyboardList(NSString *path, id (^decodeList)(NSData *data));
