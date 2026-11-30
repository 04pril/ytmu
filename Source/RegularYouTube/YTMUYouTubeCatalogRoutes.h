#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
NSURL * _Nullable YTMUYouTubeCatalogURL(NSString * _Nullable pivot);
BOOL YTMUYouTubeIsFirstPartyPage(NSURL * _Nullable url);
NSString * _Nullable YTMUYouTubeVideoIDFromURL(NSURL * _Nullable url);
NS_ASSUME_NONNULL_END
