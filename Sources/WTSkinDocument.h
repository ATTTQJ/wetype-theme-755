#import <Foundation/Foundation.h>
#import "WTSkinParts.h"

// A skin owns visual overrides, never key actions, user data or device preferences.
FOUNDATION_EXPORT BOOL WTSkinStyleIsValid(NSDictionary *style);
FOUNDATION_EXPORT NSURL *WTSkinImageDirectory(NSURL *directory);
FOUNDATION_EXPORT NSDictionary *WTSkinStyle(NSDictionary *settings);
FOUNDATION_EXPORT NSDictionary *WTSkinMergedSettings(NSDictionary *current, NSDictionary *style);
FOUNDATION_EXPORT NSDictionary *WTSkinEdit(NSDictionary *style, NSString *panel, NSArray<NSString *> *keys,
    NSDictionary *sources, BOOL dark, NSString *property, id value);

@interface WTSkinDocument : NSObject
@property(nonatomic, readonly, copy) NSString *name;
@property(nonatomic, readonly, copy) NSDictionary *style;
@property(nonatomic, readonly) BOOL canUndo;
@property(nonatomic, readonly) BOOL canRedo;
+ (NSArray<WTSkinDocument *> *)documentsAt:(NSURL *)directory error:(NSError **)error;
+ (instancetype)createAt:(NSURL *)directory name:(NSString *)name settings:(NSDictionary *)settings error:(NSError **)error;
@property(nonatomic, readonly) NSURL *imageDirectory;
- (BOOL)applyToSettings:(NSDictionary *)live save:(BOOL (^)(NSDictionary *))save error:(NSError **)error;
- (BOOL)setLayers:(NSArray *)layers forSlot:(NSString *)slot error:(NSError **)error;
- (BOOL)rename:(NSString *)name error:(NSError **)error;
- (BOOL)edit:(NSDictionary *)style error:(NSError **)error;
- (BOOL)undo:(NSError **)error;
- (BOOL)redo:(NSError **)error;
- (BOOL)remove:(NSError **)error;
@end
