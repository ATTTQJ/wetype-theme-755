#import "WTSkinDocument.h"

// Export returns a temporary file. Remove its unique parent when the picker or share sheet finishes.
FOUNDATION_EXPORT NSURL *WTExportSkin(WTSkinDocument *document, NSError **error);
FOUNDATION_EXPORT WTSkinDocument *WTImportSkin(NSURL *source, NSURL *library, NSError **error);
