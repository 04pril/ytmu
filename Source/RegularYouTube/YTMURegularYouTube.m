#import "YTMURegularYouTube.h"

static NSString *const YTOrigin = @"https://www.youtube.com";
static NSString *const YTUserAgent = @"Mozilla/5.0 (Macintosh; Intel Mac OS X 14_6) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15";

BOOL YTMURegularYouTubeEnabled(void) {
    NSDictionary *prefs = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"YTMUltimate"];
    return (!prefs[@"YTMUltimateIsEnabled"] || [prefs[@"YTMUltimateIsEnabled"] boolValue]) &&
        (!prefs[@"regularYouTubePlayback"] || [prefs[@"regularYouTubePlayback"] boolValue]);
}

BOOL YTMUYouTubeVideoIDIsValid(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] != 11) return NO;
    return [value rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-"] invertedSet]].location == NSNotFound;
}

static NSDictionary *YTDict(id value) { return [value isKindOfClass:NSDictionary.class] ? value : @{}; }

NSDictionary *YTMUYouTubeAudioFormat(NSDictionary *player, NSString *videoID) {
    if (![YTDict(player[@"playabilityStatus"])[@"status"] isEqual:@"OK"] ||
        ![YTDict(player[@"videoDetails"])[@"videoId"] isEqual:videoID]) return nil;
    id formats = YTDict(player[@"streamingData"])[@"adaptiveFormats"];
    if (![formats isKindOfClass:NSArray.class]) return nil;
    NSDictionary *best = nil;
    for (id entry in formats) {
        NSDictionary *format = YTDict(entry);
        NSString *mime = format[@"mimeType"];
        if (![mime isKindOfClass:NSString.class] || ![mime hasPrefix:@"audio/mp4;"] ||
            [mime rangeOfString:@"mp4a"].location == NSNotFound) continue;
        NSString *raw = format[@"url"];
        if (![raw isKindOfClass:NSString.class]) continue;
        NSURL *url = [NSURL URLWithString:raw];
        if (![url.scheme.lowercaseString isEqual:@"https"] || ![url.host.lowercaseString hasSuffix:@".googlevideo.com"] ||
            url.user.length || url.password.length || format[@"signatureCipher"] || format[@"drmFamilies"]) continue;
        // Native adaptive playback requires byte ranges, not just a URL.
        NSDictionary *initial = YTDict(format[@"initRange"]), *index = YTDict(format[@"indexRange"]);
        if (!initial[@"start"] || !initial[@"end"] || !index[@"start"] || !index[@"end"] ||
            [initial[@"end"] longLongValue] < [initial[@"start"] longLongValue] ||
            [index[@"end"] longLongValue] < [index[@"start"] longLongValue] ||
            [format[@"contentLength"] longLongValue] <= 0 || [format[@"itag"] intValue] <= 0) continue;
        if (!best || [format[@"bitrate"] longLongValue] > [best[@"bitrate"] longLongValue]) best = format;
    }
    return best;
}

@interface YTMURegularYouTube ()
@property NSURLSession *session;
@property dispatch_queue_t stateQueue;
@property NSMutableDictionary<NSString *, NSDictionary *> *cache;
@property NSMutableDictionary<NSString *, NSMutableArray<YTMUYouTubeCompletion> *> *pending;
@property NSMutableArray *visitorWaiters;
@property NSString *visitor;
@property NSDate *visitorDate;
@end

@implementation YTMURegularYouTube
+ (instancetype)shared {
    static YTMURegularYouTube *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        config.HTTPCookieStorage = nil;
        config.HTTPShouldSetCookies = NO;
        config.URLCredentialStorage = nil;
        config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        config.timeoutIntervalForRequest = 10;
        config.timeoutIntervalForResource = 15;
        shared = [[self alloc] initWithSession:[NSURLSession sessionWithConfiguration:config]];
    });
    return shared;
}
- (instancetype)initWithSession:(NSURLSession *)session {
    if ((self = [super init])) {
        _session = session;
        _stateQueue = dispatch_queue_create("ytmu.regular-youtube", DISPATCH_QUEUE_SERIAL);
        _cache = [NSMutableDictionary dictionary];
        _pending = [NSMutableDictionary dictionary];
        _visitorWaiters = [NSMutableArray array];
    }
    return self;
}
static NSError *YTError(NSString *message) {
    return [NSError errorWithDomain:@"YTMURegularYouTube" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
}
static NSString *YTFindVisitor(id object, NSUInteger depth) {
    if (depth > 20) return nil;
    if ([object isKindOfClass:NSString.class] && [object hasPrefix:@"Cg"] && [object length] >= 40) return object;
    if ([object isKindOfClass:NSArray.class]) {
        for (id child in object) { NSString *found = YTFindVisitor(child, depth + 1); if (found) return found; }
    }
    return nil;
}
- (void)guestSession:(void (^)(NSString * _Nullable))completion {
    // Called only on stateQueue; overlapping tracks share the same bootstrap.
    if (self.visitor && -self.visitorDate.timeIntervalSinceNow < 1800) { completion(self.visitor); return; }
    [self.visitorWaiters addObject:[completion copy]];
    if (self.visitorWaiters.count > 1) return;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[YTOrigin stringByAppendingString:@"/sw.js_data"]]];
    [request setValue:YTUserAgent forHTTPHeaderField:@"User-Agent"];
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSString *visitor = nil;
        if (!error && [(NSHTTPURLResponse *)response statusCode] == 200 && data.length < 2 * 1024 * 1024) {
            NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            if ([text hasPrefix:@")]}'"]) {
                NSRange line = [text rangeOfString:@"\n"];
                text = line.location == NSNotFound ? nil : [text substringFromIndex:NSMaxRange(line)];
            }
            NSData *json = [text dataUsingEncoding:NSUTF8StringEncoding];
            if (json) visitor = YTFindVisitor([NSJSONSerialization JSONObjectWithData:json options:NSJSONReadingFragmentsAllowed error:nil], 0);
        }
        dispatch_async(self.stateQueue, ^{
            self.visitor = visitor;
            self.visitorDate = NSDate.date;
            NSArray *waiters = self.visitorWaiters.copy;
            [self.visitorWaiters removeAllObjects];
            for (void (^waiter)(NSString *) in waiters) waiter(visitor);
        });
    }] resume];
}
- (void)finish:(NSString *)videoID player:(NSDictionary *)player error:(NSError *)error {
    dispatch_async(self.stateQueue, ^{
        if (player) {
            NSDictionary *format = YTMUYouTubeAudioFormat(player, videoID);
            NSTimeInterval ttl = MIN(300, [YTDict(player[@"streamingData"])[@"expiresInSeconds"] doubleValue] - 30);
            NSURLComponents *url = [NSURLComponents componentsWithString:format[@"url"]];
            for (NSURLQueryItem *item in url.queryItems) if ([item.name isEqual:@"expire"]) {
                ttl = MIN(ttl, item.value.doubleValue - NSDate.date.timeIntervalSince1970 - 30);
            }
            if (ttl > 0) {
                if (self.cache.count >= 32) [self.cache removeObjectForKey:self.cache.allKeys.firstObject];
                self.cache[videoID] = @{@"player":player, @"until":[NSDate dateWithTimeIntervalSinceNow:ttl]};
            }
        }
        NSArray *callbacks = self.pending[videoID].copy;
        [self.pending removeObjectForKey:videoID];
        dispatch_async(dispatch_get_main_queue(), ^{
            for (YTMUYouTubeCompletion callback in callbacks) callback(player, error);
        });
    });
}
- (void)fetchPlayer:(NSString *)videoID visitor:(NSString *)visitor refreshed:(BOOL)refreshed {
    NSMutableDictionary *client = [@{@"clientName":@"VISIONOS", @"clientVersion":@"0.1", @"osName":@"VISION_OS",
        @"osVersion":@"1.3", @"deviceMake":@"Apple", @"deviceModel":@"RealityDevice14,1", @"platform":@"MOBILE",
        @"visitorData":visitor, @"hl":NSLocale.preferredLanguages.firstObject ?: @"en"} mutableCopy];
    NSString *country = [NSLocale.currentLocale objectForKey:NSLocaleCountryCode];
    if (country) client[@"gl"] = country;
    NSDictionary *body = @{@"context":@{@"client":client}, @"videoId":videoID,
        @"contentCheckOk":@YES, @"racyCheckOk":@YES, @"videoCheckOk":@YES};
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[YTOrigin stringByAppendingString:@"/youtubei/v1/player?prettyPrint=false"]]];
    request.HTTPMethod = @"POST";
    request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    for (NSString *key in @[@"Origin", @"X-Origin"]) [request setValue:YTOrigin forHTTPHeaderField:key];
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [request setValue:YTUserAgent forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"101" forHTTPHeaderField:@"X-YouTube-Client-Name"];
    [request setValue:@"0.1" forHTTPHeaderField:@"X-YouTube-Client-Version"];
    [request setValue:visitor forHTTPHeaderField:@"X-Goog-Visitor-Id"];
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        NSDictionary *player = data && data.length < 4 * 1024 * 1024 ? YTDict([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]) : @{};
        NSDictionary *format = !error && status == 200 ? YTMUYouTubeAudioFormat(player, videoID) : nil;
        if (!format) {
            // Laya refreshes a burned guest visitor once. Keep this bounded.
            if (!refreshed && [YTDict(player[@"playabilityStatus"])[@"status"] isEqual:@"LOGIN_REQUIRED"]) {
                dispatch_async(self.stateQueue, ^{
                    self.visitor = nil;
                    [self guestSession:^(NSString *fresh) {
                        if (fresh) [self fetchPlayer:videoID visitor:fresh refreshed:YES];
                        else [self finish:videoID player:nil error:YTError(@"YouTube guest session unavailable")];
                    }];
                });
                return;
            }
            [self finish:videoID player:nil error:error ?: YTError(@"YouTube did not return playable AAC audio")];
            return;
        }
        // A player URL can look valid and still serve 403. Verify actual bytes before replacing native playback.
        NSMutableURLRequest *probe = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:format[@"url"]]];
        [probe setValue:@"bytes=0-0" forHTTPHeaderField:@"Range"];
        [probe setValue:YTUserAgent forHTTPHeaderField:@"User-Agent"];
        [[self.session dataTaskWithRequest:probe completionHandler:^(NSData *bytes, NSURLResponse *reply, NSError *probeError) {
            NSHTTPURLResponse *http = (NSHTTPURLResponse *)reply;
            NSString *type = [http.MIMEType lowercaseString];
            BOOL valid = !probeError && http.statusCode == 206 && bytes.length > 0 &&
                ([type isEqual:@"audio/mp4"] || [type isEqual:@"application/octet-stream"]);
            [self finish:videoID player:valid ? player : nil error:valid ? nil : probeError ?: YTError(@"YouTube audio range was refused")];
        }] resume];
    }] resume];
}
- (void)resolveVideoID:(NSString *)videoID completion:(YTMUYouTubeCompletion)completion {
    if (!YTMUYouTubeVideoIDIsValid(videoID)) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, YTError(@"Invalid YouTube video ID")); });
        return;
    }
    dispatch_async(self.stateQueue, ^{
        NSDictionary *cached = self.cache[videoID];
        if ([cached[@"until"] timeIntervalSinceNow] > 0) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(cached[@"player"], nil); });
            return;
        }
        [self.cache removeObjectForKey:videoID];
        if (self.pending[videoID]) { [self.pending[videoID] addObject:[completion copy]]; return; }
        self.pending[videoID] = [NSMutableArray arrayWithObject:[completion copy]];
        [self guestSession:^(NSString *visitor) {
            if (visitor) [self fetchPlayer:videoID visitor:visitor refreshed:NO];
            else [self finish:videoID player:nil error:YTError(@"YouTube guest session unavailable")];
        }];
    });
}
@end
