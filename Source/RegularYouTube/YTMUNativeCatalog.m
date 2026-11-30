#import "YTMUNativeCatalog.h"
#import "../YouTubeAuth/YTMUWebSession.h"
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
@property NSMutableDictionary *webSessions;
@property BOOL persistSessions;
@property NSUInteger webGeneration;
@end
@implementation YTMUNativeCatalog
+ (instancetype)shared {
    static YTMUNativeCatalog *client; static dispatch_once_t once;
    dispatch_once(&once, ^{
        client = [[self alloc] initWithSession:nil identityProvider:nil];
        client.persistSessions = YES;
        NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        configuration.HTTPCookieStorage = nil; configuration.HTTPShouldSetCookies = NO;
        configuration.URLCredentialStorage = nil;
        configuration.timeoutIntervalForRequest = 12; configuration.timeoutIntervalForResource = 18;
        client.session = [NSURLSession sessionWithConfiguration:configuration delegate:client delegateQueue:nil];
    }); return client;
}
- (instancetype)initWithSession:(NSURLSession *)session identityProvider:(id)provider {
    if ((self = [super init])) { _session = session; _provider = provider; _webSessions = [NSMutableDictionary dictionary]; } return self;
}
- (id)identity { return NGet(self.provider ?: NativeIdentityProvider, @"activeIdentity"); }
- (NSString *)keyForIdentity:(id)identity {
    NSString *key = NGet(identity, @"ID") ?: NGet(identity, @"userID");
    return [key isKindOfClass:NSString.class] && key.length ? key : @"guest";
}
- (NSString *)accountKey { return [self keyForIdentity:self.identity]; }
- (NSString *)accountName { return NGet(NGet(self.identity, @"userProfile"), @"displayName") ?: @""; }
- (NSDictionary *)webSession {
    NSString *key = self.accountKey;
    NSDictionary *session = self.webSessions[key];
    if (!session && self.persistSessions) { session = YTMUWebSessionRead(key); if (session) self.webSessions[key] = session; }
    return session;
}
- (NSUInteger)sessionRevision { return self.webGeneration; }
- (BOOL)isSignedIn { return YTMUWebSID(self.webSession[@"cookie"]) != nil; }
- (void)connectWebSession:(NSDictionary *)session completion:(YTMUCatalogCompletion)completion {
    NSString *account = self.accountKey;
    [self request:@"browse" fields:@{@"browseId":@"FEplaylist_aggregation"} webSession:session requireAccount:YES completion:^(NSDictionary *page, NSError *error) {
        if (error) { completion(nil, error); return; }
        if (![page[@"authenticated"] boolValue]) { completion(nil, NError(@"YouTube가 로그인 상태를 확인하지 못했습니다. 다시 로그인해 주세요. (auth-unconfirmed)", @"YouTube did not confirm the login. Sign in again. (auth-unconfirmed)")); return; }
        if (![account isEqual:self.accountKey]) { completion(nil, NError(@"계정이 바뀌었습니다. 다시 연결해 주세요.", @"Account changed. Reconnect.")); return; }
        if (self.persistSessions && !YTMUWebSessionWrite(account, session)) { completion(nil, NError(@"로그인 정보를 저장하지 못했습니다. 앱 서명을 확인해 주세요.", @"Could not save the login session. Check the app signing.")); return; }
        self.webSessions[account] = session; self.webGeneration++;
        completion(page, nil);
    }];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completion { completion(nil); }
- (void)request:(NSString *)endpoint fields:(NSDictionary *)fields requireAccount:(BOOL)requireAccount completion:(YTMUCatalogCompletion)completion {
    // Public search deliberately stays public, even when the Music app is signed in.
    [self request:endpoint fields:fields webSession:requireAccount ? self.webSession : nil requireAccount:requireAccount completion:completion];
}
- (void)request:(NSString *)endpoint fields:(NSDictionary *)fields webSession:(NSDictionary *)webSession requireAccount:(BOOL)requireAccount completion:(YTMUCatalogCompletion)completion {
    NSString *account = self.accountKey; NSUInteger generation = self.webGeneration;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![account isEqual:self.accountKey] || generation != self.webGeneration) { completion(nil, NError(@"계정이 바뀌었습니다. 다시 불러와 주세요.", @"Account changed. Refresh the list.")); return; }
        NSString *cookie = webSession[@"cookie"], *authorization = YTMUWebAuthorization(cookie, (long long)NSDate.date.timeIntervalSince1970);
        if (requireAccount && !authorization) {
            completion(nil, NError(@"‘YouTube 계정 연결’을 눌러 목록을 불러올 계정을 연결해 주세요.", @"Tap Connect YouTube to connect the account for your library.")); return;
        }
        NSString *version = webSession[@"clientVersion"] ?: @"2.20260708.00.00";
        NSString *agent = @"Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0";
        NSMutableDictionary *client = [@{@"clientName":@"WEB", @"clientVersion":version,
            @"hl":fields[@"catalogLanguage"] ?: ([fields[@"browseId"] isEqual:@"FEplaylist_aggregation"] ? @"en" : ([NSLocale.preferredLanguages.firstObject componentsSeparatedByString:@"-"].firstObject ?: @"en"))} mutableCopy];
        NSString *country = [NSLocale.currentLocale objectForKey:NSLocaleCountryCode]; if (country) client[@"gl"] = country;
        NSMutableDictionary *context = [@{@"client":client} mutableCopy];
        if (authorization) context[@"user"] = [webSession[@"dataSyncId"] length] ? @{@"onBehalfOfUser":webSession[@"dataSyncId"]} : @{};
        NSMutableDictionary *body = [fields mutableCopy]; body[@"context"] = context; [body removeObjectForKey:@"catalogLanguage"];
        NSURL *url = [NSURL URLWithString:[@"https://www.youtube.com/youtubei/v1/" stringByAppendingFormat:@"%@?prettyPrint=false", endpoint]];
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
        request.HTTPMethod = @"POST"; request.HTTPShouldHandleCookies = NO;
        request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
        NSDictionary *headers = @{@"Content-Type":@"application/json", @"User-Agent":agent,
            @"Origin":@"https://www.youtube.com", @"X-Origin":@"https://www.youtube.com", @"Referer":@"https://www.youtube.com/",
            @"X-YouTube-Client-Name":@"1", @"X-YouTube-Client-Version":version};
        for (NSString *key in headers) [request setValue:headers[key] forHTTPHeaderField:key];
        if (authorization) {
            [request setValue:authorization forHTTPHeaderField:@"Authorization"];
            [request setValue:cookie forHTTPHeaderField:@"Cookie"];
            [request setValue:webSession[@"authUser"] ?: @"0" forHTTPHeaderField:@"X-Goog-AuthUser"];
            [request setValue:@"true" forHTTPHeaderField:@"X-Youtube-Bootstrap-Logged-In"];
            if ([webSession[@"pageId"] length]) [request setValue:webSession[@"pageId"] forHTTPHeaderField:@"X-Goog-PageId"];
        }
        __block BOOL finished = NO;
        void (^finish)(NSDictionary *, NSError *) = ^(NSDictionary *result, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (finished) return; finished = YES;
                if (![self.accountKey isEqual:account] || generation != self.webGeneration) completion(nil, NError(@"계정이 바뀌었습니다. 다시 불러와 주세요.", @"Account changed. Refresh the list."));
                else completion(result, error);
            });
        };
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            finish(nil, NError(@"목록 요청 시간이 초과됐습니다. 다시 시도해 주세요.", @"Loading timed out. Try again."));
        });
        [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
            NSDictionary *json = data.length && data.length <= 8 * 1024 * 1024 ? NDict([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]) : @{};
            id loginState = NDict(NDict(json[@"responseContext"])[@"mainAppWebResponseContext"])[@"loggedOut"];
            BOOL hasLoginState = [loginState respondsToSelector:@selector(boolValue)];
            BOOL loggedOut = hasLoginState && [loginState boolValue];
            if (requireAccount && (loggedOut || status == 401 || status == 403)) {
                finish(nil, NError([NSString stringWithFormat:@"YouTube 계정 연결을 다시 확인해 주세요. (%@, HTTP %ld%@)", endpoint, (long)status, loggedOut ? @", loggedOut" : @""],
                    [NSString stringWithFormat:@"Reconnect YouTube. (%@, HTTP %ld%@)", endpoint, (long)status, loggedOut ? @", loggedOut" : @""])); return;
            }
            if (error || status != 200 || !json.count || json[@"error"]) {
                // Only operation/status/error code are shown. Never expose cookies or account data.
                NSString *reason = error ? [NSString stringWithFormat:@"network %ld", (long)error.code] : [NSString stringWithFormat:@"HTTP %ld, %@", (long)status, json[@"error"] ? @"api-error" : (!json.count ? @"invalid-response" : @"status")];
                finish(nil, NError([NSString stringWithFormat:@"목록 요청에 실패했습니다. (%@, %@)", endpoint, reason], [NSString stringWithFormat:@"Request failed. (%@, %@)", endpoint, reason])); return;
            }
            if ([endpoint isEqual:@"player"]) { finish(json, nil); return; }
            BOOL content = NO;
            for (NSString *key in @[@"contents", @"continuationContents", @"onResponseReceivedActions", @"onResponseReceivedEndpoints", @"onResponseReceivedCommands"]) if (json[key]) { content = YES; break; }
            if (!content) { finish(nil, NError(@"YouTube가 목록을 반환하지 않았습니다. 계정 연결을 확인해 주세요. (browse-content)", @"YouTube returned no list. Check the account connection. (browse-content)")); return; }
            NSDictionary *result = @{@"tracks":YTMUCatalogParseRows(json, NO), @"playlists":YTMUCatalogParseRows(json, YES),
                @"continuation":YTMUCatalogContinuation(json) ?: @"", @"savedFilter":YTMUCatalogSavedFilter(json) ?: @{}, @"authenticated":@(authorization && hasLoginState && !loggedOut)};
            finish(result, nil);
        }] resume];
    });
}
- (void)playlistCollection:(NSString *)continuation completion:(YTMUCatalogCompletion)completion {
    NSString *account = self.accountKey; NSUInteger generation = self.webGeneration;
    id decoded = continuation.length ? [NSJSONSerialization JSONObjectWithData:[continuation dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
    if (continuation.length && ![decoded isKindOfClass:NSArray.class]) { completion(nil, NError(@"목록을 새로고침해 주세요.", @"Refresh the list.")); return; }
    NSMutableArray *queue = continuation.length ? [decoded mutableCopy] : [NSMutableArray arrayWithObject:@{@"browseId":@"FEplaylist_aggregation"}];
    NSMutableArray *rows = [NSMutableArray array], *next = [NSMutableArray array]; NSMutableSet *seen = [NSMutableSet set];
    __block BOOL loaded = NO; __block NSError *failure; __block void (^pump)(void);
    pump = ^{
        if (![account isEqual:self.accountKey] || generation != self.webGeneration) { completion(nil, NError(@"계정이 바뀌었습니다. 다시 불러와 주세요.", @"Account changed. Refresh the list.")); pump = nil; return; }
        if (!queue.count) {
            NSString *token = next.count ? [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:next options:0 error:nil] encoding:NSUTF8StringEncoding] : @"";
            completion(loaded ? @{@"playlists":rows, @"tracks":@[], @"continuation":token, @"warning":failure.localizedDescription ?: @""} : nil, loaded ? nil : failure); pump = nil; return;
        }
        NSMutableDictionary *fields = [queue.firstObject mutableCopy]; [queue removeObjectAtIndex:0];
        // Saved is an English chip in Laya; keep the same locale for every page.
        fields[@"catalogLanguage"] = @"en";
        [self request:@"browse" fields:fields requireAccount:YES completion:^(NSDictionary *page, NSError *error) {
            if (error) failure = error;
            if (page) {
                loaded = YES;
                for (NSDictionary *row in page[@"playlists"]) if (![seen containsObject:row[@"id"]] && ![@[@"LL", @"LM", @"WL"] containsObject:row[@"id"]]) { [rows addObject:row]; [seen addObject:row[@"id"]]; }
                if ([page[@"continuation"] length]) [next addObject:@{@"continuation":page[@"continuation"]}];
                if (!continuation.length && [fields[@"browseId"] isEqual:@"FEplaylist_aggregation"] && !fields[@"params"] && [page[@"savedFilter"] count]) [queue addObject:page[@"savedFilter"]];
            }
            pump();
        }];
    }; pump();
}
- (void)browse:(NSString *)browseID continuation:(NSString *)continuation completion:(YTMUCatalogCompletion)completion {
    if ([browseID isEqual:@"FEplaylist_aggregation"]) { [self playlistCollection:continuation completion:completion]; return; }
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
    NSString *account = self.accountKey; NSUInteger generation = self.webGeneration;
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
        if (![account isEqual:self.accountKey] || generation != self.webGeneration) { if (!done) { done = YES; completion(nil, NError(@"계정이 바뀌었습니다. 다시 불러와 주세요.", @"Account changed. Refresh the list.")); } pump = nil; return; }
        while (pending < 4 && next < unknown.count) {
            NSDictionary *row = unknown[next++]; pending++;
            [self request:@"player" fields:@{@"videoId":row[@"id"]} requireAccount:YES completion:^(NSDictionary *metadata, NSError *error) {
                NSDictionary *details = NDict(metadata[@"videoDetails"]);
                NSString *category = NDict(NDict(metadata[@"microformat"])[@"playerMicroformatRenderer"])[@"category"];
                NSString *musicType = details[@"musicVideoType"];
                if ([details[@"videoId"] isEqual:row[@"id"]] && ((category && [category caseInsensitiveCompare:@"Music"] == NSOrderedSame) ||
                    [musicType isEqual:@"MUSIC_VIDEO_TYPE_ATV"] || [musicType isEqual:@"MUSIC_VIDEO_TYPE_OMV"] || [details[@"author"] hasSuffix:@" - Topic"])) [accepted addObject:row];
                pending--; if (pump) pump();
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
    NSString *account = self.accountKey; NSUInteger generation = self.webGeneration;
    NSDictionary *tokens = continuation.length ? NDict([NSJSONSerialization JSONObjectWithData:[continuation dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil]) : @{};
    if (continuation.length && !tokens.count) { completion(nil, NError(@"목록을 새로고침해 주세요.", @"Refresh the list.")); return; }
    __block NSUInteger remaining = 0;
    NSMutableDictionary *pages = [NSMutableDictionary dictionary], *errors = [NSMutableDictionary dictionary];
    NSArray *sources = @[@"VLLM", @"VLLL"];
    for (NSString *source in sources) if (!continuation.length || [tokens[source] length]) remaining++;
    if (!remaining) { completion(@{@"tracks":@[], @"continuation":@""}, nil); return; }
    void (^received)(NSString *, NSDictionary *, NSError *) = ^(NSString *source, NSDictionary *page, NSError *error) {
        if (page) pages[source] = page; if (error) errors[source] = error;
        if (--remaining) return;
        if (![account isEqual:self.accountKey] || generation != self.webGeneration) { completion(nil, NError(@"계정이 바뀌었습니다. 다시 불러와 주세요.", @"Account changed. Refresh the list.")); return; }
        if (!pages.count) { completion(nil, errors[@"VLLL"] ?: errors.allValues.firstObject); return; }
        NSMutableArray *tracks = [NSMutableArray array]; NSMutableSet *seen = [NSMutableSet set]; NSMutableDictionary *next = [NSMutableDictionary dictionary];
        for (NSString *key in sources) {
            for (NSDictionary *row in pages[key][@"tracks"]) if (![seen containsObject:row[@"id"]]) { [tracks addObject:row]; [seen addObject:row[@"id"]]; }
            if ([pages[key][@"continuation"] length]) next[key] = pages[key][@"continuation"];
        }
        NSString *token = next.count ? [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:next options:0 error:nil] encoding:NSUTF8StringEncoding] : @"";
        completion(@{@"tracks":tracks, @"continuation":token, @"warning":errors.allValues.firstObject ? [errors.allValues.firstObject localizedDescription] : @""}, nil);
    };
    for (NSString *source in sources) {
        if (continuation.length && ![tokens[source] length]) continue;
        [self browse:source continuation:tokens[source] completion:^(NSDictionary *page, NSError *error) {
            if (!page || [source isEqual:@"VLLM"]) { received(source, page, error); return; }
            [self filterLikedRows:page completion:^(NSDictionary *filtered, NSError *failure) { received(source, filtered, failure); }];
        }];
    }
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
