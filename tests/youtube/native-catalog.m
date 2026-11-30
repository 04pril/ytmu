#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include "../../Source/RegularYouTube/YTMURegularYouTube.m"
#include "../../Source/RegularYouTube/YTMUCatalogParser.m"
#include "../../Source/RegularYouTube/YTMUNativeCatalog.m"
static NSUInteger checks, requests, metadataRequests;
static BOOL holdAuthorization;
static void (^pendingAuthorization)(NSError *);
static void Check(BOOL ok, NSString *name) { if (!ok) { NSLog(@"FAIL: %@", name); exit(1); } checks++; }
static NSDictionary *Video(NSString *identifier, NSString *artist) {
    return @{@"compactVideoData":@{@"videoData":@{@"metadata":@{@"title":@"노래", @"byline":artist}, @"thumbnail":@{@"image":@{@"sources":@[@{@"url":@"https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg"}]}}, @"timestampText":@"3:25"}, @"onTap":@{@"innertubeCommand":@{@"watchEndpoint":@{@"videoId":identifier}}}}};
}
static NSDictionary *Playlist(void) {
    return @{@"videoWithContextData":@{@"videoData":@{@"thumbnail":@{@"isPlaylist":@YES}, @"lockupMetadata":@{@"lockupMetadataViewModel":@{@"title":@{@"content":@"내 재생목록"}}}}, @"onTap":@{@"innertubeCommand":@{@"browseEndpoint":@{@"browseId":@"VLPL_fixture"}}}}};
}
@interface AccountAuthorization : NSObject @end
@implementation AccountAuthorization
- (void)authorizeRequest:(NSMutableURLRequest *)request completionHandler:(void (^)(NSError *))completion {
    Check([request.URL.host isEqual:@"youtubei.googleapis.com"], @"authorize only the native Google API endpoint");
    [request setValue:@"Bearer fixture-native-token" forHTTPHeaderField:@"Authorization"];
    if (holdAuthorization) pendingAuthorization = [completion copy]; else completion(nil);
}
@end
@interface Account : NSObject
@property NSString *userID, *pageID, *dataSyncID;
@property id authorization;
@end
@implementation Account
- (NSString *)ID { return self.userID; }
@end
@interface IdentityProvider : NSObject
@property Account *activeIdentity;
@end
@implementation IdentityProvider @end
@interface CatalogProtocol : NSURLProtocol @end
@implementation CatalogProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return YES; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)stopLoading {}
- (void)startLoading {
    requests++;
    NSMutableData *body = self.request.HTTPBody.mutableCopy;
    if (!body && self.request.HTTPBodyStream) {
        body = [NSMutableData data]; NSInputStream *stream = self.request.HTTPBodyStream; [stream open]; uint8_t buffer[4096]; NSInteger length;
        while ((length = [stream read:buffer maxLength:sizeof(buffer)]) > 0) [body appendBytes:buffer length:length]; [stream close];
    }
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:body options:0 error:nil];
    Check([json[@"context"][@"client"][@"clientName"] isEqual:@"IOS"], @"regular YouTube client, never IOS_MUSIC");
    Check(![self.request valueForHTTPHeaderField:@"Cookie"], @"no browser cookies or web-session dependency");
    if (![self.request.URL.path hasSuffix:@"search"] || [self.request valueForHTTPHeaderField:@"Authorization"].length)
        Check([[self.request valueForHTTPHeaderField:@"Authorization"] isEqual:@"Bearer fixture-native-token"], @"reuse native Google account authorization");
    NSDictionary *result;
    if ([self.request.URL.path hasSuffix:@"player"]) {
        metadataRequests++; NSString *identifier = json[@"videoId"];
        result = @{@"videoDetails":@{@"videoId":identifier}, @"microformat":@{@"playerMicroformatRenderer":@{@"category":[identifier isEqual:@"musicmusic1"] ? @"Music" : @"People & Blogs"}}};
    } else if ([json[@"browseId"] isEqual:@"FEplaylist_aggregation"]) {
        Check([json[@"context"][@"user"][@"onBehalfOfUser"] isEqual:@"brand-fixture"], @"use active brand profile scope");
        result = @{@"contents":@[Playlist()], @"continuationContents":@{@"continuations":@[@{@"nextContinuationData":@{@"continuation":@"page2"}}]}};
    } else if ([json[@"browseId"] isEqual:@"VLLL"]) {
        result = @{@"contents":@[Video(@"abcdefghijk", @"가수 - Topic"), Video(@"talktalk123", @"일상"), Video(@"musicmusic1", @"가수")]};
    } else if (json[@"continuation"]) {
        result = @{@"onResponseReceivedCommands":@[@{@"appendContinuationItemsAction":@{@"continuationItems":@[Video(@"zyxwvutsrqp", @"다른 가수 - Topic")]}}]};
    } else result = @{@"contents":@[Video(@"abcdefghijk", @"가수 - Topic"), Video(@"abcdefghijk", @"가수 - Topic")]};
    NSData *data = [NSJSONSerialization dataWithJSONObject:result options:0 error:nil];
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type":@"application/json"}];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed]; [self.client URLProtocol:self didLoadData:data]; [self.client URLProtocolDidFinishLoading:self];
}
@end
static void Wait(BOOL (^done)(void)) { NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5]; while (!done() && deadline.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]]; Check(done(), @"asynchronous catalog request finishes"); }
int main(int argc, const char **argv) { @autoreleasepool {
    NSArray *rows = YTMUCatalogParseRows(@{@"contents":@[Video(@"abcdefghijk", @"가수 - Topic"),Video(@"abcdefghijk", @"duplicate")]},NO);
    Check(rows.count == 1 && [rows[0][@"id"] isEqual:@"abcdefghijk"], @"parse real iOS compact video model and deduplicate");
    Check([rows[0][@"artist"] isEqual:@"가수 - Topic"] && [rows[0][@"duration"] isEqual:@"3:25"], @"native artist and duration");
    rows = YTMUCatalogParseRows(@{@"contents":@[Playlist()]},YES);
    Check(rows.count == 1 && [rows[0][@"id"] isEqual:@"PL_fixture"] && [rows[0][@"title"] isEqual:@"내 재생목록"], @"parse modern native playlist card");
    Check(YTMUCatalogParseRows(@{@"contents":@[Playlist()]},NO).count == 0, @"playlist thumbnail cannot become a song");
    NSDictionary *continuation = @{@"header":@{@"continuationCommand":@{@"token":@"wrong-filter"}}, @"contents":@[@{@"continuationItemRenderer":@{@"continuationEndpoint":@{@"continuationCommand":@{@"token":@"correct-page"}}}}]};
    Check([YTMUCatalogContinuation(continuation) isEqual:@"correct-page"], @"pagination token belongs to the list, not header filters");
    NSDictionary *musicRow = @{@"musicResponsiveListItemRenderer":@{@"playlistItemData":@{@"videoId":@"abcdefghijk"}, @"flexColumns":@[@{@"musicResponsiveListItemFlexColumnRenderer":@{@"text":@{@"runs":@[@{@"text":@"음악 제목"}]}}},@{@"musicResponsiveListItemFlexColumnRenderer":@{@"text":@{@"runs":@[@{@"text":@"아티스트"}]}}}]}};
    Check([YTMUCatalogParseRows(@{@"contents":@[musicRow]},NO).firstObject[@"title"] isEqual:@"음악 제목"], @"legacy Music rows remain compatible");
    IdentityProvider *provider = [IdentityProvider new]; Account *account = [Account new]; account.userID = @"ytmu-catalog-fixture-A"; account.dataSyncID = @"account-fixture||brand-fixture"; account.authorization = [AccountAuthorization new]; provider.activeIdentity = account;
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration; config.protocolClasses = @[CatalogProtocol.class]; config.HTTPCookieStorage = nil;
    YTMUNativeCatalog *client = [[YTMUNativeCatalog alloc] initWithSession:[NSURLSession sessionWithConfiguration:config] identityProvider:provider];
    __block BOOL done = NO;
    [client browse:@"FEplaylist_aggregation" continuation:nil completion:^(NSDictionary *page, NSError *error) { Check(!error && [page[@"playlists"] count] == 1 && [page[@"continuation"] isEqual:@"page2"], @"account playlists load without a web view"); done = YES; }]; Wait(^BOOL{ return done; });
    done = NO; [client likedMusic:nil completion:^(NSDictionary *page, NSError *error) { Check(!error && [page[@"tracks"] count] == 2, @"likes contain verified music and exclude non-music videos"); done = YES; }]; Wait(^BOOL{ return done; }); Check(metadataRequests == 2, @"verify unknown liked videos from player music metadata");
    done = NO; [client browse:@"VLPL_fixture" continuation:@"page2" completion:^(NSDictionary *page, NSError *error) { Check(!error && [page[@"tracks"][0][@"id"] isEqual:@"zyxwvutsrqp"], @"continuation response appends native songs"); done = YES; }]; Wait(^BOOL{ return done; });
    NSString *key = [client recentKey]; id saved = [NSUserDefaults.standardUserDefaults objectForKey:key]; [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    NSDictionary *track = YTMUCatalogParseRows(@{@"contents":@[Video(@"abcdefghijk", @"가수 - Topic")]},NO)[0]; [client rememberTrack:track]; [client rememberTrack:track]; Check(client.recentTracks.count == 1, @"home recents store one row per track");
    holdAuthorization = YES; done = NO; [client browse:@"FEplaylist_aggregation" continuation:nil completion:^(NSDictionary *page, NSError *error) { Check(!page && error, @"discard data after an account switch"); done = YES; }]; Wait(^BOOL{ return pendingAuthorization != nil; });
    Account *other = [Account new]; other.userID = @"ytmu-catalog-fixture-B"; provider.activeIdentity = other; Check(client.recentTracks.count == 0, @"recent tracks are separated by account"); pendingAuthorization(nil); pendingAuthorization = nil; Wait(^BOOL{ return done; }); holdAuthorization = NO;
    NSUInteger before = requests; done = NO; [client browse:@"VLLL" continuation:nil completion:^(NSDictionary *page, NSError *error) { Check(!page && error, @"signed-out library asks for native account login"); done = YES; }]; Wait(^BOOL{ return done; }); Check(requests == before, @"never fetch a guest library as the signed-in user");
    done = NO; [client search:@"노래" completion:^(NSDictionary *page, NSError *error) { Check(page && !error && [page[@"tracks"] count] == 1, @"music search works without signing into a browser"); done = YES; }]; Wait(^BOOL{ return done; });
    if (saved) [NSUserDefaults.standardUserDefaults setObject:saved forKey:key]; else [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    if (argc > 1) { NSDictionary *actual = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]] options:0 error:nil]; NSArray *parsed = YTMUCatalogParseRows(actual,NO); Check(parsed.count > 0, @"parse live regular YouTube iOS search response"); printf("Live native response: %lu tracks\n",(unsigned long)parsed.count); }
    if (argc > 2) { NSDictionary *actual = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[2]]] options:0 error:nil]; NSArray *parsed = YTMUCatalogParseRows(actual,YES); Check(parsed.count > 0, @"parse live native playlist model used by the account library"); printf("Live native response: %lu playlists\n",(unsigned long)parsed.count); }
    printf("PASS: %lu native catalog checks (mock account/network; no real account login)\n",(unsigned long)checks); return 0;
} }
