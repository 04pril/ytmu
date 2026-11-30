#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
typedef void (^YTMUYouTubeCompletion)(NSDictionary * _Nullable player, NSError * _Nullable error);

// Guest www.youtube.com playback, ported from Laya's IosRegularYouTube.
// No Music cookies, proxy configuration, or third-party stream service.
@interface YTMURegularYouTube : NSObject
+ (instancetype)shared;
- (instancetype)initWithSession:(NSURLSession *)session;
- (void)resolveVideoID:(NSString *)videoID completion:(YTMUYouTubeCompletion)completion;
@end

BOOL YTMURegularYouTubeEnabled(void);
BOOL YTMUYouTubeVideoIDIsValid(id value);
NSDictionary * _Nullable YTMUYouTubeAudioFormat(NSDictionary *player, NSString *videoID);
BOOL YTMUApplyYouTubePlayer(id response, NSDictionary *player, NSString *videoID);
void YTMUInstallYouTubePlayback(void);
NS_ASSUME_NONNULL_END
