#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#define YTMU_YOUTUBE_TEST 1
#include "../../Source/RegularYouTube/YTMURegularYouTube.m"
#include "../../Source/RegularYouTube/YTMUYouTubePlayback.m"
#include "../../Source/RegularYouTube/YTMUYouTubeCatalogRoutes.m"

static NSUInteger checks, networkCalls, playerCalls, probeCalls, guestCalls;
static BOOL rejectAudio, guestFailure, nativeFailure;
static NSString *const videoID = @"abcdefghijk";
static void Check(BOOL condition, NSString *label) {
    if (!condition) { NSLog(@"FAIL: %@", label); exit(1); }
    checks++;
}
static NSDictionary *Fixture(void) {
    return @{@"playabilityStatus":@{@"status":@"OK"},
        @"videoDetails":@{@"videoId":videoID, @"title":@"Test song", @"author":@"Test artist", @"lengthSeconds":@"180", @"channelId":@"UC_fixture"},
        @"streamingData":@{@"expiresInSeconds":@"3600", @"adaptiveFormats":@[
            @{@"itag":@140, @"mimeType":@"audio/mp4; codecs=\"mp4a.40.2\"", @"bitrate":@128000,
              @"url":@"https://rr1.googlevideo.com/videoplayback?expire=9999999999", @"contentLength":@"10000",
              @"initRange":@{@"start":@"0",@"end":@"699"}, @"indexRange":@{@"start":@"700",@"end":@"999"}}]}};
}
@interface FixtureProtocol : NSURLProtocol @end
@implementation FixtureProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return YES; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)stopLoading {}
- (void)startLoading {
    NSURLRequest *request = self.request;
    @synchronized (FixtureProtocol.class) { networkCalls++; }
    Check(![request valueForHTTPHeaderField:@"Cookie"] && ![request valueForHTTPHeaderField:@"Authorization"], @"guest never sends account credentials");
    Check(![request.URL.host containsString:@"music.youtube"], @"all playback requests use regular YouTube");
    NSData *data; NSInteger status = 200;
    NSString *mime = @"application/json";
    if ([request.URL.path isEqual:@"/sw.js_data"]) {
        guestCalls++;
        NSString *bootstrap = [@"\x29\x5d\x7d\x27\n" stringByAppendingString:@"[\"Cgtabcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJK\"]"];
        data = [bootstrap dataUsingEncoding:NSUTF8StringEncoding];
        if (guestFailure) status = 503;
    } else if ([request.URL.path isEqual:@"/youtubei/v1/player"]) {
        playerCalls++;
        Check([[request valueForHTTPHeaderField:@"X-YouTube-Client-Name"] isEqual:@"101"], @"Laya visionOS profile");
        Check([[request valueForHTTPHeaderField:@"Origin"] isEqual:@"https://www.youtube.com"], @"ordinary YouTube origin");
        data = [NSJSONSerialization dataWithJSONObject:Fixture() options:0 error:nil];
    } else {
        probeCalls++;
        Check([[request valueForHTTPHeaderField:@"Range"] isEqual:@"bytes=0-0"], @"probe validates media bytes");
        data = [@"x" dataUsingEncoding:NSUTF8StringEncoding];
        status = rejectAudio ? 403 : 206;
        mime = @"audio/mp4";
    }
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:request.URL statusCode:status HTTPVersion:@"HTTP/1.1"
        headerFields:@{@"Content-Type":mime, @"Content-Length":[NSString stringWithFormat:@"%lu",(unsigned long)data.length], @"Content-Range":@"bytes 0-0/10000"}];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:data];
    [self.client URLProtocolDidFinishLoading:self];
}
@end

// Mock the private classes observed in the 9.44.2 IPA. The real iOS compiler check is separate.
@interface EnumDescriptor : NSObject
- (BOOL)getValue:(int32_t *)value forEnumTextFormatName:(NSString *)name;
@end
@implementation EnumDescriptor
- (BOOL)getValue:(int32_t *)value forEnumTextFormatName:(NSString *)name { *value = 7; return [name isEqual:@"OK"]; }
@end
@interface FieldDescriptor : NSObject
@property EnumDescriptor *enumDescriptor;
@end
@implementation FieldDescriptor @end
@interface Descriptor : NSObject
- (id)fieldWithName:(NSString *)name;
@end
@implementation Descriptor
- (id)fieldWithName:(NSString *)name { FieldDescriptor *f = [FieldDescriptor new]; f.enumDescriptor = [EnumDescriptor new]; return f; }
@end
@interface YTIPlayabilityStatus : NSObject
@property int status;
@property BOOL playableInBackground;
+ (id)descriptor;
@end
@implementation YTIPlayabilityStatus
+ (id)descriptor { return [Descriptor new]; }
@end
@interface YTIRange : NSObject
@property long long start, end;
@end
@implementation YTIRange @end
@interface YTIFormatStream : NSObject
@property NSString *URL, *mimeType;
@property int itag, bitrate;
@property long long contentLength;
@property (getter=rangeForInitialization) YTIRange *initRange;
@property YTIRange *indexRange;
@end
@implementation YTIFormatStream @end
@interface YTIStreamingData : NSObject
@property NSMutableArray *adaptiveFormatsArray;
@property long long expiresInSeconds;
@end
@implementation YTIStreamingData @end
@interface YTIVideoDetails : NSObject
@property NSString *videoId, *title, *author, *channelId;
@property unsigned long long lengthSeconds;
@end
@implementation YTIVideoDetails @end
@interface YTIPlayerResponse : NSObject <NSCopying>
@property YTIVideoDetails *videoDetails;
@property YTIStreamingData *streamingData;
@property YTIPlayabilityStatus *playabilityStatus;
@property id playerConfig;
@end
@implementation YTIPlayerResponse
- (id)copyWithZone:(NSZone *)zone {
    YTIPlayerResponse *p = [YTIPlayerResponse new];
    p.videoDetails = self.videoDetails; p.streamingData = self.streamingData;
    p.playabilityStatus = self.playabilityStatus; p.playerConfig = self.playerConfig; return p;
}
@end
@interface YTPlayerResponse : NSObject
@property (readonly) YTIPlayerResponse *playerData;
@end
@implementation YTPlayerResponse
- (instancetype)initWithPlayerData:(id)data responseDate:(id)date offlineStateDate:(id)offlineDate mutableState:(id)state trailer:(BOOL)trailer {
    if ((self = [super init])) _playerData = data;
    return self;
}
@end
@interface Request : NSObject
@property NSString *videoId;
@end
@implementation Request @end
static YTPlayerResponse *Native(void) {
    YTIPlayerResponse *proto = [YTIPlayerResponse new]; proto.videoDetails = [YTIVideoDetails new];
    proto.videoDetails.videoId = videoID; proto.playerConfig = @"native config";
    return [[YTPlayerResponse alloc] initWithPlayerData:proto responseDate:nil offlineStateDate:nil mutableState:nil trailer:NO];
}
@interface YTPlayerService : NSObject
- (void)makePlayerRequest:(id)request responseBlock:(void (^)(id))success errorBlock:(void (^)(id))failure;
- (id)makePlaybackRequest:(id)request responseBlock:(void (^)(id))success errorBlock:(void (^)(id))failure;
- (void)makePrefetchPlayerRequest:(id)request responseBlock:(void (^)(id))success errorBlock:(void (^)(id))failure;
@end
static YTPlayerResponse *lastNative;
@implementation YTPlayerService
- (void)makePlayerRequest:(id)request responseBlock:(void (^)(id))success errorBlock:(void (^)(id))failure {
    if (nativeFailure) failure(@"native error"); else { lastNative = Native(); success(lastNative); }
}
- (id)makePlaybackRequest:(id)request responseBlock:(void (^)(id))success errorBlock:(void (^)(id))failure {
    [self makePlayerRequest:request responseBlock:success errorBlock:failure]; return @"cancel token";
}
- (void)makePrefetchPlayerRequest:(id)request responseBlock:(void (^)(id))success errorBlock:(void (^)(id))failure {
    [self makePlayerRequest:request responseBlock:success errorBlock:failure];
}
@end
static YTMURegularYouTube *resolver;
static YTMURegularYouTube *Resolver(void) {
    NSURLSessionConfiguration *c = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    c.protocolClasses = @[FixtureProtocol.class]; c.HTTPCookieStorage = nil;
    return [[YTMURegularYouTube alloc] initWithSession:[NSURLSession sessionWithConfiguration:c]];
}
static void Await(BOOL (^done)(void)) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!done() && until.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    Check(done(), @"asynchronous request completes without blocking main thread");
}
static void Pref(BOOL enabled) {
    [NSUserDefaults.standardUserDefaults setObject:@{@"YTMUltimateIsEnabled":@YES,@"regularYouTubePlayback":@(enabled)} forKey:@"YTMUltimate"];
}
int main(void) { @autoreleasepool {
    NSDictionary *saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"YTMUltimate"];
    Check([YTMUYouTubeCatalogURL(@"FEmusic_home").host isEqual:@"m.youtube.com"], @"home bypasses the region-gated Music catalog");
    Check([YTMUYouTubeCatalogURL(@"FEmusic_library_landing").path isEqual:@"/feed/library"], @"library uses regular YouTube account page");
    Check(!YTMUYouTubeCatalogURL(@"BHdownloadsVC") && !YTMUYouTubeCatalogURL(@"FEmusic_explore"), @"unrelated native tabs remain native");
    Check(YTMUYouTubeIsFirstPartyPage([NSURL URLWithString:@"https://accounts.google.com/ServiceLogin"]), @"allow first-party login");
    Check(!YTMUYouTubeIsFirstPartyPage([NSURL URLWithString:@"https://accounts.google.com.attacker.example/login"]), @"reject sign-in lookalike host");
    Check(!YTMUYouTubeIsFirstPartyPage([NSURL URLWithString:@"http://m.youtube.com/"]) &&
        !YTMUYouTubeIsFirstPartyPage([NSURL URLWithString:@"https://user:secret@m.youtube.com/"]), @"reject insecure and credential-bearing catalog navigation");
    Check([YTMUYouTubeVideoIDFromURL([NSURL URLWithString:@"https://m.youtube.com/watch?v=abcdefghijk&list=PL_fixture"]) isEqual:videoID], @"video handoff keeps selected video ID");
    Check([YTMUYouTubeVideoIDFromURL([NSURL URLWithString:@"https://www.youtube.com/shorts/abcdefghijk"]) isEqual:videoID], @"shorts handoff validates ID");
    Check(!YTMUYouTubeVideoIDFromURL([NSURL URLWithString:@"https://accounts.google.com/watch?v=abcdefghijk"]) &&
        !YTMUYouTubeVideoIDFromURL([NSURL URLWithString:@"https://m.youtube.com/watch?v=invalid"]), @"login or malformed URLs cannot trigger native playback");
    Check(YTMUYouTubeVideoIDIsValid(videoID) && !YTMUYouTubeVideoIDIsValid(@"../../evil"), @"validate IDs");
    Check(YTMUYouTubeAudioFormat(Fixture(), videoID) != nil, @"select playable AAC");
    Check(!YTMUYouTubeAudioFormat(Fixture(), @"wrongwrong1"), @"never substitute another video");
    NSMutableDictionary *bad = [Fixture() mutableCopy]; bad[@"playabilityStatus"] = @{@"status":@"LOGIN_REQUIRED"};
    Check(!YTMUYouTubeAudioFormat(bad, videoID), @"reject unplayable responses");
    NSMutableDictionary *format = [Fixture()[@"streamingData"][@"adaptiveFormats"][0] mutableCopy];
    format[@"url"] = @"https://googlevideo.com.attacker.example/audio";
    bad[@"playabilityStatus"] = @{@"status":@"OK"}; bad[@"streamingData"] = @{@"adaptiveFormats":@[format]};
    Check(!YTMUYouTubeAudioFormat(bad, videoID), @"reject lookalike media host");
    YTPlayerResponse *native = Native(); id oldProto = native.playerData, config = native.playerData.playerConfig;
    Check(YTMUApplyYouTubePlayer(native, Fixture(), videoID), @"replace native stream");
    Check(native.playerData != oldProto && [oldProto streamingData] == nil, @"stage a copy without altering the cached proto");
    Check(native.playerData.playerConfig == config && native.playerData.videoDetails == [oldProto videoDetails], @"preserve native metadata and player config");
    Check(native.playerData.playabilityStatus.status == 7, @"resolve OK from descriptor, not a hardcoded enum");
    Check(native.playerData.streamingData.adaptiveFormatsArray.count == 1 &&
        [[native.playerData.streamingData.adaptiveFormatsArray.firstObject rangeForInitialization] end] == 699, @"map native range fields");
    Check(!YTMUApplyYouTubePlayer([NSObject new], Fixture(), videoID), @"unknown app ABI stays untouched");
    resolver = Resolver(); __block NSUInteger count = 0;
    for (int i = 0; i < 2; i++) [resolver resolveVideoID:videoID completion:^(NSDictionary *p, NSError *e) {
        Check(p && !e && NSThread.isMainThread, @"return validated player on main queue"); count++;
    }];
    Await(^BOOL{ return count == 2; });
    Check(playerCalls == 1 && probeCalls == 1 && guestCalls == 1, @"coalesce duplicate playback and guest-session requests");
    NSUInteger before = networkCalls;
    [resolver resolveVideoID:videoID completion:^(NSDictionary *p, NSError *e) { count++; }];
    Await(^BOOL{ return count == 3; }); Check(before == networkCalls, @"reuse a probed unexpired URL");
    [resolver setValue:[NSMutableDictionary dictionaryWithObject:@{@"player":Fixture(),@"until":[NSDate distantPast]} forKey:videoID] forKey:@"cache"];
    [resolver resolveVideoID:videoID completion:^(NSDictionary *p, NSError *e) { count++; }];
    Await(^BOOL{ return count == 4; }); Check(networkCalls == before + 2, @"refresh expired URLs while retaining guest session");
    resolver = Resolver(); rejectAudio = YES; __block BOOL completed = NO;
    [resolver resolveVideoID:videoID completion:^(NSDictionary *p, NSError *e) { Check(!p && e, @"reject media that serves 403"); completed = YES; }];
    Await(^BOOL{ return completed; }); rejectAudio = NO;
    resolver = Resolver(); guestFailure = YES; completed = NO;
    [resolver resolveVideoID:videoID completion:^(NSDictionary *p, NSError *e) { Check(!p && e, @"guest bootstrap failure terminates request"); completed = YES; }];
    Await(^BOOL{ return completed; }); guestFailure = NO;
    resolver = Resolver();
    Method shared = class_getClassMethod(YTMURegularYouTube.class, @selector(shared));
    method_setImplementation(shared, imp_implementationWithBlock(^id(id cls) { return resolver; }));
    Pref(YES); YTMUInstallYouTubePlayback(); YTMUInstallYouTubePlayback();
    Request *request = [Request new]; request.videoId = videoID;
    YTPlayerService *service = [YTPlayerService new]; completed = NO;
    id token = [service makePlaybackRequest:request responseBlock:^(YTPlayerResponse *r) {
        Check(r.playerData.streamingData != nil, @"native service supplies regular YouTube audio"); completed = YES;
    } errorBlock:^(id error) { Check(NO, @"unexpected native error"); }];
    Check([token isEqual:@"cancel token"], @"preserve native cancellation token"); Await(^BOOL{ return completed; });
    Pref(NO); completed = NO;
    [service makePlayerRequest:request responseBlock:^(YTPlayerResponse *r) {
        Check(!r.playerData.streamingData && r == lastNative, @"disabled mode returns exact native response synchronously"); completed = YES;
    } errorBlock:nil]; Check(completed, @"disabled feature adds no asynchronous work");
    Check(YTSyntheticResponse(Fixture(), videoID) != nil, @"construct synthetic response");
    Pref(YES); nativeFailure = YES; completed = NO;
    [service makePlayerRequest:request responseBlock:^(YTPlayerResponse *r) {
        Check(r.playerData.streamingData && [r.playerData.videoDetails.title isEqual:@"Test song"], @"regular YouTube recovers a native transport error"); completed = YES;
    } errorBlock:^(id error) { Check(NO, @"unexpected transport fallback failure"); }];
    Await(^BOOL{ return completed; });
    resolver = Resolver(); rejectAudio = YES; completed = NO;
    [service makePlayerRequest:request responseBlock:^(id r) { Check(NO, @"must not invent playback on failure"); } errorBlock:^(id e) {
        Check([e isEqual:@"native error"], @"preserve original native error when direct audio also fails"); completed = YES;
    }]; Await(^BOOL{ return completed; });
    if (saved) [NSUserDefaults.standardUserDefaults setObject:saved forKey:@"YTMUltimate"];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:@"YTMUltimate"];
    printf("PASS: %lu regular YouTube checks (mock network/native service; not an iPhone playback test)\n", (unsigned long)checks);
    return 0;
} }
