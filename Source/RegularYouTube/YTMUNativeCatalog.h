#import <Foundation/Foundation.h>

typedef void (^YTMUCatalogCompletion)(NSDictionary *page, NSError *error);
void YTMUCatalogObserveIdentityProvider(id provider);
NSArray<NSDictionary *> *YTMUCatalogParseRows(NSDictionary *json, BOOL playlists);
NSString *YTMUCatalogContinuation(NSDictionary *json);
NSDictionary *YTMUCatalogSavedFilter(NSDictionary *json);

@interface YTMUNativeCatalog : NSObject
+ (instancetype)shared;
- (instancetype)initWithSession:(NSURLSession *)session identityProvider:(id)provider;
- (NSString *)accountKey;
- (NSString *)accountName;
- (BOOL)isSignedIn;
- (NSUInteger)sessionRevision;
// Connect only after an authenticated WEB browse succeeds; credentials stay in Keychain.
- (void)connectWebSession:(NSDictionary *)session completion:(YTMUCatalogCompletion)completion;
- (void)browse:(NSString *)browseID continuation:(NSString *)continuation completion:(YTMUCatalogCompletion)completion;
- (void)search:(NSString *)query completion:(YTMUCatalogCompletion)completion;
- (void)likedMusic:(NSString *)continuation completion:(YTMUCatalogCompletion)completion;
- (NSArray<NSDictionary *> *)recentTracks;
- (void)rememberTrack:(NSDictionary *)track;
@end
