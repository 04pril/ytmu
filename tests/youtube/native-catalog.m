#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include "../../Source/YouTubeAuth/YTMUWebSession.m"
#include "../../Source/RegularYouTube/YTMURegularYouTube.m"
#include "../../Source/RegularYouTube/YTMUCatalogParser.m"
#include "../../Source/RegularYouTube/YTMUNativeCatalog.m"
static NSUInteger checks, requests, metadataRequests;
static NSString *responseMode;
static BOOL holdResponse;
static void (^pendingResponse)(void);
static void Check(BOOL ok, NSString *name) { if (!ok) { NSLog(@"FAIL: %@", name); exit(1); } checks++; }
static NSDictionary *FixtureSession(void) { return @{@"cookie":@"SAPISID=fixture-sid; SID=fixture-other", @"pageId":@"brand-fixture", @"dataSyncId":@"brand-fixture", @"authUser":@"2"}; }
static NSDictionary *Video(NSString *identifier, NSString *artist) {
    return @{@"videoRenderer":@{@"videoId":identifier, @"title":@{@"simpleText":@"노래"}, @"shortBylineText":@{@"simpleText":artist}, @"lengthText":@{@"simpleText":@"3:25"}, @"thumbnail":@{@"thumbnails":@[@{@"url":@"https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg"}]}}};
}
static NSDictionary *PlaylistID(NSString *identifier) { return @{@"gridPlaylistRenderer":@{@"playlistId":identifier, @"title":@{@"simpleText":@"내 재생목록"}}}; }
static NSDictionary *Playlist(void) { return PlaylistID(@"PL_fixture"); }
@interface AccountAuthorization : NSObject @end
@implementation AccountAuthorization
- (void)authorizeRequest:(id)request completionHandler:(id)completion { Check(NO, @"must never use native Music OAuth for WEB library requests"); }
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
    if (!body && self.request.HTTPBodyStream) { body = [NSMutableData data]; NSInputStream *stream = self.request.HTTPBodyStream; [stream open]; uint8_t buffer[4096]; NSInteger length; while ((length = [stream read:buffer maxLength:sizeof(buffer)]) > 0) [body appendBytes:buffer length:length]; [stream close]; }
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:body options:0 error:nil];
    Check([self.request.URL.host isEqual:@"www.youtube.com"], @"same www.youtube.com origin as Laya");
    Check([json[@"context"][@"client"][@"clientName"] isEqual:@"WEB"], @"same WEB client as Laya");
    Check([[self.request valueForHTTPHeaderField:@"X-YouTube-Client-Name"] isEqual:@"1"], @"WEB client ID 1");
    Check([[self.request valueForHTTPHeaderField:@"Origin"] isEqual:@"https://www.youtube.com"] && [[self.request valueForHTTPHeaderField:@"X-Origin"] isEqual:@"https://www.youtube.com"], @"Laya origin headers");
    Check([json[@"context"][@"client"][@"clientVersion"] isEqual:@"2.20260708.00.00"], @"Laya WEB profile version");
    BOOL public = [self.request.URL.path hasSuffix:@"search"];
    if (public) Check(![self.request valueForHTTPHeaderField:@"Authorization"] && ![self.request valueForHTTPHeaderField:@"Cookie"], @"search is independent of native or WEB login");
    else {
        NSString *auth = [self.request valueForHTTPHeaderField:@"Authorization"];
        long long timestamp = [[[auth componentsSeparatedByString:@" "].lastObject componentsSeparatedByString:@"_"].firstObject longLongValue];
        Check([auth isEqual:YTMUWebAuthorization(FixtureSession()[@"cookie"], timestamp)] && timestamp > 0, @"Laya SAPISIDHASH signs the exact cookie/origin/timestamp");
        Check([[self.request valueForHTTPHeaderField:@"Cookie"] isEqual:FixtureSession()[@"cookie"]], @"signed request carries matching WEB cookie");
        Check([[self.request valueForHTTPHeaderField:@"X-Goog-AuthUser"] isEqual:@"2"] && [[self.request valueForHTTPHeaderField:@"X-Goog-PageId"] isEqual:@"brand-fixture"] && [json[@"context"][@"user"][@"onBehalfOfUser"] isEqual:@"brand-fixture"], @"Laya account and brand profile scope");
    }
    NSDictionary *result;
    NSInteger status = 200;
    if ([responseMode isEqual:@"loggedOut"]) result = @{@"responseContext":@{@"mainAppWebResponseContext":@{@"loggedOut":@YES}}, @"contents":@[]};
    else if ([responseMode isEqual:@"forbidden"]) { status = 403; result = @{@"error":@{@"message":@"private server detail must never appear"}}; }
    else if ([responseMode isEqual:@"missing"]) result = @{@"responseContext":@{}};
    else if ([responseMode isEqual:@"unconfirmed"]) result = @{@"contents":@[]};
    else if ([self.request.URL.path hasSuffix:@"player"]) { metadataRequests++; result = @{@"videoDetails":@{@"videoId":json[@"videoId"]}, @"microformat":@{@"playerMicroformatRenderer":@{@"category":[json[@"videoId"] isEqual:@"musicmusic1"] ? @"Music" : @"People & Blogs"}}}; }
    else if ([json[@"browseId"] isEqual:@"FEplaylist_aggregation"]) {
        Check([json[@"context"][@"client"][@"hl"] isEqual:@"en"], @"English Saved filter like Laya");
        result = @{@"contents":@[Playlist(), @{@"chipCloudChipRenderer":@{@"text":@{@"simpleText":@"Saved"}, @"isSelected":@NO, @"navigationEndpoint":@{@"continuationCommand":@{@"token":@"saved-page"}}}}], @"continuationContents":@{@"continuations":@[@{@"nextContinuationData":@{@"continuation":@"page2"}}]}};
    } else if ([json[@"continuation"] isEqual:@"saved-page"]) result = @{@"contents":@[Playlist(), PlaylistID(@"PL_saved")]};
    else if ([json[@"browseId"] isEqual:@"VLLM"]) result = @{@"contents":@[Video(@"abcdefghijk", @"가수 - Topic"), Video(@"lmlmlmlmlm1", @"LM 가수")], @"continuationContents":@{@"continuations":@[@{@"nextContinuationData":@{@"continuation":@"lm-page2"}}]}};
    else if ([json[@"browseId"] isEqual:@"VLLL"]) result = @{@"contents":@[Video(@"abcdefghijk", @"가수 - Topic"), Video(@"talktalk123", @"일상"), Video(@"musicmusic1", @"가수")]};
    else if (json[@"continuation"]) result = @{@"onResponseReceivedActions":@[@{@"appendContinuationItemsAction":@{@"continuationItems":@[Video(@"zyxwvutsrqp", @"다른 가수 - Topic"), PlaylistID(@"PL_next")]}}]};
    else result = @{@"contents":@[Video(@"abcdefghijk", @"가수 - Topic"), Video(@"abcdefghijk", @"가수 - Topic")]};
    if (!responseMode) { NSMutableDictionary *confirmed = result.mutableCopy; confirmed[@"responseContext"] = @{@"mainAppWebResponseContext":@{@"loggedOut":@NO}}; result = confirmed; }
    NSData *data = [NSJSONSerialization dataWithJSONObject:result options:0 error:nil];
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type":@"application/json"}];
    void (^deliver)(void) = ^{ [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed]; [self.client URLProtocol:self didLoadData:data]; [self.client URLProtocolDidFinishLoading:self]; };
    if (holdResponse) pendingResponse = deliver; else deliver();
}
@end
static void Wait(BOOL (^done)(void)) { NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5]; while (!done() && deadline.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]]; Check(done(), @"asynchronous request finishes"); }
int main(int argc, const char **argv) { @autoreleasepool {
    Check([YTMUWebSID(@"NOTSAPISID=wrong; __Secure-1PAPISID=one; __Secure-3PAPISID=three; SAPISID=fixture-sid") isEqual:@"fixture-sid"], @"exact SID name and Laya precedence");
    Check(!YTMUWebSID(@"NOTSAPISID=wrong"), @"substring cookie name cannot authorize");
    Check([YTMUWebAuthorization(@"SAPISID=fixture-sid",1700000000) isEqual:@"SAPISIDHASH 1700000000_d0d389109f467f7db592fd5808f19d2be7851f99"], @"known independent SHA1 vector");
    NSMutableArray *cookies = [NSMutableArray array];
    for (NSString *domain in @[@".youtube.com", @"music.youtube.com", @"evil.youtube.com"]) [cookies addObject:[NSHTTPCookie cookieWithProperties:@{NSHTTPCookieName:[domain isEqual:@".youtube.com"] ? @"SAPISID" : @"excluded", NSHTTPCookieValue:@"fixture-sid", NSHTTPCookieDomain:domain, NSHTTPCookiePath:@"/"}]];
    NSDictionary *capture = YTMUWebSessionCapture(cookies,@{@"loggedIn":@"true", @"dataSyncId":@"account||brand", @"authUser":@"2", @"clientName":@"MWEB", @"clientVersion":@"mobile-wrong"});
    Check([capture[@"cookie"] isEqual:@"SAPISID=fixture-sid"] && [capture[@"dataSyncId"] isEqual:@"brand"] && !capture[@"clientVersion"], @"capture exact origin cookies, normalize scope, reject MWEB version");
    Check(!YTMUWebSessionCapture(cookies,@{@"loggedIn":@"false"}), @"cookies without signed-in page cannot connect");
    Check([YTMUWebSessionCapture(cookies,@{@"loggedIn":@"true", @"pageId":@"page", @"dataSyncId":@"account||brand"})[@"dataSyncId"] isEqual:@"page"], @"page ID takes precedence as in Laya");
    NSArray *rows = YTMUCatalogParseRows(@{@"contents":@[Video(@"abcdefghijk", @"가수 - Topic"),Video(@"abcdefghijk", @"duplicate")]},NO);
    Check(rows.count == 1 && [rows[0][@"artist"] isEqual:@"가수 - Topic"] && [rows[0][@"duration"] isEqual:@"3:25"], @"WEB rows retain title/artist/duration and deduplicate");
    IdentityProvider *provider = [IdentityProvider new]; Account *account = [Account new]; account.userID = @"ytmu-catalog-fixture-A"; account.authorization = [AccountAuthorization new]; provider.activeIdentity = account;
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration; config.protocolClasses = @[CatalogProtocol.class]; config.HTTPCookieStorage = nil;
    YTMUNativeCatalog *client = [[YTMUNativeCatalog alloc] initWithSession:[NSURLSession sessionWithConfiguration:config] identityProvider:provider];
    __block BOOL done = NO;
    [client browse:@"VLLL" continuation:nil completion:^(NSDictionary *page, NSError *error) { Check(!page && error && !requests, @"native OAuth login alone is never treated as WEB login"); done = YES; }]; Wait(^BOOL{ return done; });
    for (NSString *mode in @[@"loggedOut", @"forbidden", @"missing", @"unconfirmed"]) {
        responseMode = mode; done = NO;
        [client connectWebSession:FixtureSession() completion:^(NSDictionary *page, NSError *error) { Check(!page && error && !client.isSignedIn, @"failed real-access check never marks the session connected"); Check(![error.localizedDescription containsString:@"private server detail"] && ![error.localizedDescription containsString:@"fixture-sid"], @"safe failure diagnostics exclude secrets/server contents"); done = YES; }]; Wait(^BOOL{ return done; });
    }
    responseMode = nil; done = NO;
    [client connectWebSession:FixtureSession() completion:^(NSDictionary *page, NSError *error) { Check(page && !error && client.isSignedIn, @"only successful authenticated browse connects the WEB session"); done = YES; }]; Wait(^BOOL{ return done; });
    __block NSString *next;
    done = NO; [client browse:@"FEplaylist_aggregation" continuation:nil completion:^(NSDictionary *page, NSError *error) { Check(!error && [page[@"playlists"] count] == 2, @"merge created and Saved playlists without duplicates"); next = page[@"continuation"]; done = YES; }]; Wait(^BOOL{ return done; });
    done = NO; [client browse:@"FEplaylist_aggregation" continuation:next completion:^(NSDictionary *page, NSError *error) { Check(!error && [page[@"playlists"] count] == 1, @"playlist collection continuation remains usable"); done = YES; }]; Wait(^BOOL{ return done; });
    done = NO; [client likedMusic:nil completion:^(NSDictionary *page, NSError *error) { Check(!error && [page[@"tracks"] count] == 3 && [page[@"continuation"] length], @"merge VLLM and music-filtered VLLL, preserving pagination"); next = page[@"continuation"]; done = YES; }]; Wait(^BOOL{ return done; }); Check(metadataRequests == 2, @"verify ordinary liked videos with actual music metadata");
    done = NO; [client likedMusic:next completion:^(NSDictionary *page, NSError *error) { Check(!error && [page[@"tracks"] count] == 1, @"continue only unfinished like sources"); done = YES; }]; Wait(^BOOL{ return done; });
    done = NO; [client search:@"노래" completion:^(NSDictionary *page, NSError *error) { Check(!error && [page[@"tracks"] count] == 1, @"public search with linked account sends no credentials"); done = YES; }]; Wait(^BOOL{ return done; });
    NSString *key = client.recentKey; id saved = [NSUserDefaults.standardUserDefaults objectForKey:key]; [NSUserDefaults.standardUserDefaults removeObjectForKey:key]; [client rememberTrack:rows[0]]; [client rememberTrack:rows[0]]; Check(client.recentTracks.count == 1, @"deduplicate recent tracks");
    holdResponse = YES; done = NO; [client browse:@"VLLL" continuation:nil completion:^(NSDictionary *page, NSError *error) { Check(!page && error, @"discard response after native account switch"); done = YES; }]; Wait(^BOOL{ return pendingResponse != nil; });
    Account *other = [Account new]; other.userID = @"fixture-B"; other.authorization = [AccountAuthorization new]; provider.activeIdentity = other; Check(!client.isSignedIn && !client.recentTracks.count, @"WEB session and recents stay isolated per native account"); pendingResponse(); pendingResponse = nil; holdResponse = NO; Wait(^BOOL{ return done; });
    provider.activeIdentity = account; done = NO; NSUInteger before = requests;
    [client browse:@"VLLL" continuation:nil completion:^(NSDictionary *page, NSError *error) { Check(!page && error, @"account switch before queued request rejects the old cookie"); done = YES; }];
    provider.activeIdentity = other; Wait(^BOOL{ return done; }); Check(requests == before, @"old account cookie is not sent under the new account");
    if (saved) [NSUserDefaults.standardUserDefaults setObject:saved forKey:key]; else [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    if (argc > 1) { NSDictionary *actual = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]] options:0 error:nil]; NSArray *parsed = YTMUCatalogParseRows(actual,NO); Check(parsed.count > 0, @"parse live public WEB search response"); printf("Live public WEB response: %lu tracks\n",(unsigned long)parsed.count); }
    printf("PASS: %lu WEB catalog checks (mock private account; no real account login)\n",(unsigned long)checks); return 0;
} }
