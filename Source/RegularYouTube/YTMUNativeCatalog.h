#import <Foundation/Foundation.h>

typedef void (^YTMUCatalogCompletion)(NSDictionary *page, NSError *error);
void YTMUCatalogObserveIdentityProvider(id provider);
NSArray<NSDictionary *> *YTMUCatalogParseRows(NSDictionary *json, BOOL playlists);
NSString *YTMUCatalogContinuation(NSDictionary *json);

@interface YTMUNativeCatalog : NSObject
+ (instancetype)shared;
- (instancetype)initWithSession:(NSURLSession *)session identityProvider:(id)provider;
- (NSString *)accountKey;
- (NSString *)accountName;
- (BOOL)isSignedIn;
- (void)browse:(NSString *)browseID continuation:(NSString *)continuation completion:(YTMUCatalogCompletion)completion;
- (void)search:(NSString *)query completion:(YTMUCatalogCompletion)completion;
- (void)likedMusic:(NSString *)continuation completion:(YTMUCatalogCompletion)completion;
- (NSArray<NSDictionary *> *)recentTracks;
- (void)rememberTrack:(NSDictionary *)track;
@end
