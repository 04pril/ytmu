#import "YTMUNativeCatalog.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <CommonCrypto/CommonDigest.h>

static __weak id NativeIdentityProvider;
void YTMUCatalogObserveIdentityProvider(id provider) { NativeIdentityProvider = provider; }
static id NGet(id object, NSString *key) {
    if (![object respondsToSelector:NSSelectorFromString(key)]) return nil;
    @try { return [object valueForKey:key]; } @catch (__unused NSException *exception) { return nil; }
}
static NSError *NError(NSString *ko, NSString *en) {
    NSString *text = [NSLocale.preferredLanguages.firstObject hasPrefix:@"ko"] ? ko : en;
    return [NSError errorWithDomain:@"YTMUNativeCatalog" code:1 userInfo:@{NSLocalizedDescriptionKey:text}];
}
static NSDictionary *NDict(id value) { return [value isKindOfClass:NSDictionary.class] ? value : @{}; }
@interface YTMUNativeCatalog () <NSURLSessionTaskDelegate>
@property NSURLSession *session;
@property (weak) id provider;
@end
@implementation YTMUNativeCatalog
+ (instancetype)shared {
    static YTMUNativeCatalog *client; static dispatch_once_t once;
    dispatch_once(&once, ^{
        client = [[self alloc] initWithSession:nil identityProvider:nil];
        NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        configuration.HTTPCookieStorage = nil; configuration.HTTPShouldSetCookies = NO;
        configuration.URLCredentialStorage = nil;
        configuration.timeoutIntervalForRequest = 12; configuration.timeoutIntervalForResource = 18;
        client.session = [NSURLSession sessionWithConfiguration:configuration delegate:client delegateQueue:nil];
    }); return client;
}
- (instancetype)initWithSession:(NSURLSession *)session identityProvider:(id)provider {
    if ((self = [super init])) { _session = session; _provider = provider; } return self;
}
- (id)identity { return NGet(self.provider ?: NativeIdentityProvider, @"activeIdentity"); }
- (NSString *)keyForIdentity:(id)identity {
    NSString *key = NGet(identity, @"ID") ?: NGet(identity, @"userID");
    return [key isKindOfClass:NSString.class] && key.length ? key : @"guest";
}
- (NSString *)accountKey { return [self keyForIdentity:self.identity]; }
- (NSString *)accountName { return NGet(NGet(self.identity, @"userProfile"), @"displayName") ?: @""; }
- (BOOL)isSignedIn { return NGet(self.identity, @"authorization") != nil; }
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completion {
    // OAuth authorization is scoped to this one Google endpoint, never redirects.
    completion(nil);
}
- (void)request:(NSString *)endpoint fields:(NSDictionary *)fields requireAccount:(BOOL)requireAccount completion:(YTMUCatalogCompletion)completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        id identity = self.identity;
        id authorization = NGet(identity, @"authorization");
        NSString *account = [self keyForIdentity:identity];
        if (requireAccount && !authorization) {
            completion(nil, NError(@"앱의 계정 메뉴에서 Google에 로그인한 뒤 다시 불러와 주세요.", @"Sign in through the app's account menu, then refresh.")); return;
        }
        NSString *agent = @"com.google.ios.youtube/21.26.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)";
        NSMutableDictionary *client = [@{@"clientName":@"IOS", @"clientVersion":@"21.26.4", @"deviceMake":@"Apple",
            @"deviceModel":@"iPhone16,2", @"osName":@"iPhone", @"osVersion":@"18.3.2.22D82", @"userAgent":agent,
            @"hl":[NSLocale.preferredLanguages.firstObject componentsSeparatedByString:@"-"].firstObject ?: @"en"} mutableCopy];
        NSString *country = [NSLocale.currentLocale objectForKey:NSLocaleCountryCode]; if (country) client[@"gl"] = country;
        NSString *visitor = NGet(identity, @"visitorData"); if (visitor.length) client[@"visitorData"] = visitor;
        NSMutableDictionary *context = [@{@"client":client} mutableCopy];
        NSString *scope = NGet(identity, @"dataSyncID");
        if ([scope containsString:@"||"]) {
            NSArray *parts = [scope componentsSeparatedByString:@"||"];
            scope = [parts.lastObject length] ? parts.lastObject : parts.firstObject;
        }
        if (authorization && scope.length) context[@"user"] = @{@"onBehalfOfUser":scope};
        NSMutableDictionary *body = [fields mutableCopy]; body[@"context"] = context;
        NSURL *url = [NSURL URLWithString:[@"https://youtubei.googleapis.com/youtubei/v1/" stringByAppendingFormat:@"%@?prettyPrint=false", endpoint]];
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
        request.HTTPMethod = @"POST"; request.HTTPShouldHandleCookies = NO;
        request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        [request setValue:agent forHTTPHeaderField:@"User-Agent"];
        [request setValue:@"5" forHTTPHeaderField:@"X-YouTube-Client-Name"];
        [request setValue:@"21.26.4" forHTTPHeaderField:@"X-YouTube-Client-Version"];
        NSString *page = NGet(identity, @"pageID"); if (authorization && page.length) [request setValue:page forHTTPHeaderField:@"X-Goog-PageId"];
        __block BOOL finished = NO;
        void (^finish)(NSDictionary *, NSError *) = ^(NSDictionary *result, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (finished) return; finished = YES;
                if (![self.accountKey isEqual:account]) completion(nil, NError(@"계정이 바뀌었습니다. 다시 불러와 주세요.", @"Account changed. Refresh the list."));
                else completion(result, error);
            });
        };
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            finish(nil, NError(@"목록 요청 시간이 초과됐습니다. 다시 시도해 주세요.", @"Loading timed out. Try again."));
        });
        void (^send)(NSError *) = ^(NSError *authError) {
            if (authError) { finish(nil, NError(@"앱 계정 인증에 실패했습니다. 계정 메뉴를 확인해 주세요.", @"Account authorization failed. Check the app's account menu.")); return; }
            if (authorization && ![request valueForHTTPHeaderField:@"Authorization"].length) {
                finish(nil, NError(@"앱 계정 인증을 적용하지 못했습니다.", @"Could not authorize the account request.")); return;
            }
            [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                NSInteger status = [(NSHTTPURLResponse *)response statusCode];
                NSDictionary *json = data.length && data.length <= 8 * 1024 * 1024 ? NDict([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]) : @{};
                if (error || status != 200 || !json.count || json[@"error"]) {
                    finish(nil, NError(@"음악 목록을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.", @"Could not load music. Try again shortly.")); return;
                }
                if ([endpoint isEqual:@"player"]) { finish(json, nil); return; }
                NSDictionary *result = @{@"tracks":YTMUCatalogParseRows(json, NO), @"playlists":YTMUCatalogParseRows(json, YES),
                    @"continuation":YTMUCatalogContinuation(json) ?: @""};
                finish(result, nil);
            }] resume];
        };
        if (!authorization) { send(nil); return; }
        SEL authorize = NSSelectorFromString(@"authorizeRequest:completionHandler:");
        Method method = class_getInstanceMethod([authorization class], authorize);
        char type[32];
        BOOL supported = method && method_getNumberOfArguments(method) == 4;
        if (supported) { method_getReturnType(method, type, sizeof(type)); supported = !strcmp(type, "v"); }
        if (supported) { method_getArgumentType(method, 2, type, sizeof(type)); supported = !strcmp(type, "@"); }
        if (supported) { method_getArgumentType(method, 3, type, sizeof(type)); supported = !strcmp(type, "@?"); }
        if (!supported) { finish(nil, NError(@"이 앱 버전의 계정 연결을 지원하지 않습니다.", @"This app version's account interface is unsupported.")); return; }
        ((void (*)(id, SEL, id, id))objc_msgSend)(authorization, authorize, request, send);
    });
}
- (void)browse:(NSString *)browseID continuation:(NSString *)continuation completion:(YTMUCatalogCompletion)completion {
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    fields[continuation.length ? @"continuation" : @"browseId"] = continuation.length ? continuation : browseID;
    [self request:@"browse" fields:fields requireAccount:YES completion:completion];
}
- (void)search:(NSString *)query completion:(YTMUCatalogCompletion)completion {
    [self request:@"search" fields:@{@"query":query} requireAccount:NO completion:^(NSDictionary *page, NSError *error) {
        if (!page) { completion(nil, error); return; }
        NSArray *ranked = [page[@"tracks"] sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            NSInteger (^score)(NSDictionary *) = ^NSInteger(NSDictionary *row) {
                NSString *title = [row[@"title"] lowercaseString], *artist = [row[@"artist"] lowercaseString];
                NSInteger rank = [artist hasSuffix:@" - topic"] ? 20 : 0;
                if ([title containsString:@"official audio"] || [title containsString:@"official music"]) rank += 8;
                if (([title containsString:@"cover"] || [title containsString:@"노래방"]) && ![[query lowercaseString] containsString:@"cover"]) rank -= 15;
                return rank;
            };
            NSInteger x = score(a), y = score(b); return x == y ? NSOrderedSame : x > y ? NSOrderedAscending : NSOrderedDescending;
        }];
        NSMutableDictionary *result = page.mutableCopy; result[@"tracks"] = ranked; completion(result, nil);
    }];
}
- (void)filterLikedRows:(NSDictionary *)page completion:(YTMUCatalogCompletion)completion {
    NSArray *rows = page[@"tracks"] ?: @[];
    NSMutableArray *accepted = [NSMutableArray array];
    NSMutableArray *unknown = [NSMutableArray array];
    for (NSDictionary *row in rows) {
        if ([row[@"artist"] hasSuffix:@" - Topic"] || [@[@"MUSIC_VIDEO_TYPE_ATV", @"MUSIC_VIDEO_TYPE_OMV"] containsObject:row[@"musicType"]]) [accepted addObject:row];
        else [unknown addObject:row];
    }
    __block NSUInteger next = 0, pending = 0; __block BOOL done = NO;
    __block void (^pump)(void);
    pump = ^{
        while (pending < 4 && next < unknown.count) {
            NSDictionary *row = unknown[next++]; pending++;
            [self request:@"player" fields:@{@"videoId":row[@"id"]} requireAccount:YES completion:^(NSDictionary *metadata, NSError *error) {
                NSDictionary *details = NDict(metadata[@"videoDetails"]);
                NSString *category = NDict(NDict(metadata[@"microformat"])[@"playerMicroformatRenderer"])[@"category"];
                NSString *musicType = details[@"musicVideoType"];
                if ([details[@"videoId"] isEqual:row[@"id"]] && ((category && [category caseInsensitiveCompare:@"Music"] == NSOrderedSame) ||
                    [musicType isEqual:@"MUSIC_VIDEO_TYPE_ATV"] || [musicType isEqual:@"MUSIC_VIDEO_TYPE_OMV"] || [details[@"author"] hasSuffix:@" - Topic"])) [accepted addObject:row];
                pending--; pump();
            }];
        }
        if (!pending && next == unknown.count && !done) {
            done = YES;
            NSMutableArray *ordered = [NSMutableArray array];
            for (NSDictionary *row in rows) if ([accepted containsObject:row]) [ordered addObject:row];
            NSMutableDictionary *result = page.mutableCopy; result[@"tracks"] = ordered;
            void (^callback)(NSDictionary *, NSError *) = completion; pump = nil; callback(result, nil);
        }
    }; pump();
}
- (void)likedMusic:(NSString *)continuation completion:(YTMUCatalogCompletion)completion {
    // As in Laya, regular YouTube's likes are filtered using actual music metadata.
    [self browse:@"VLLL" continuation:continuation completion:^(NSDictionary *page, NSError *error) {
        if (!page) { completion(nil, error); return; }
        [self filterLikedRows:page completion:completion];
    }];
}
- (NSString *)recentKey {
    NSData *data = [self.accountKey dataUsingEncoding:NSUTF8StringEncoding]; unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest); NSMutableString *key = [NSMutableString stringWithString:@"YTMU.recent."];
    for (NSUInteger i = 0; i < sizeof(digest); i++) [key appendFormat:@"%02x", digest[i]]; return key;
}
- (NSArray<NSDictionary *> *)recentTracks {
    NSArray *saved = [NSUserDefaults.standardUserDefaults arrayForKey:self.recentKey]; return saved ?: @[];
}
- (void)rememberTrack:(NSDictionary *)track {
    if (![track[@"kind"] isEqual:@"track"]) return;
    NSMutableArray *rows = self.recentTracks.mutableCopy;
    NSIndexSet *old = [rows indexesOfObjectsPassingTest:^BOOL(NSDictionary *row, NSUInteger idx, BOOL *stop) { return [row[@"id"] isEqual:track[@"id"]]; }];
    [rows removeObjectsAtIndexes:old]; [rows insertObject:track atIndex:0];
    if (rows.count > 40) [rows removeObjectsInRange:NSMakeRange(40, rows.count - 40)];
    [NSUserDefaults.standardUserDefaults setObject:rows forKey:self.recentKey];
}
@end
