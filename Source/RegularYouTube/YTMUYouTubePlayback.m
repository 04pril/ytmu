#import "YTMURegularYouTube.h"
#import <objc/message.h>
#import <objc/runtime.h>

static const char YTResolvedKey;
@interface NSObject (YTMUPlayerResponseInitializer)
- (instancetype)initWithPlayerData:(id)data responseDate:(id)date offlineStateDate:(id)offlineDate
    mutableState:(id)state trailer:(BOOL)trailer;
@end
static id YTGet(id object, NSString *key) {
    if (![object respondsToSelector:NSSelectorFromString(key)]) return nil;
    @try { return [object valueForKey:key]; } @catch (__unused NSException *exception) { return nil; }
}
static BOOL YTSet(id object, NSString *key, id value) {
    NSString *setter = [NSString stringWithFormat:@"set%@%@:", [key substringToIndex:1].uppercaseString, [key substringFromIndex:1]];
    if (![object respondsToSelector:NSSelectorFromString(setter)]) return NO;
    // YouTube's JSON encodes 64-bit protobuf integers as strings. KVC's unsigned
    // scalar setters require NSNumber, even though signed setters accept NSString.
    Method method = class_getInstanceMethod([object class], NSSelectorFromString(setter));
    if (!method) return NO;
    char type[32] = {0}; method_getArgumentType(method, 2, type, sizeof(type));
    if (value && strchr("cqisCQISlLB", type[0]) && [value respondsToSelector:@selector(longLongValue)])
        value = @([value longLongValue]);
    else if (value && strchr("fd", type[0]) && [value respondsToSelector:@selector(doubleValue)])
        value = @([value doubleValue]);
    @try { [object setValue:value forKey:key]; return YES; } @catch (__unused NSException *exception) { return NO; }
}
static BOOL YTCopyFields(id object, NSDictionary *json, NSArray<NSString *> *keys) {
    for (NSString *key in keys) {
        id value = json[key];
        if (value && value != NSNull.null && !YTSet(object, key, value)) return NO;
    }
    return YES;
}

BOOL YTMUApplyYouTubePlayer(id response, NSDictionary *player, NSString *videoID) {
    NSDictionary *json = YTMUYouTubeAudioFormat(player, videoID);
    if (!json) return NO;
    id proto = YTGet(response, @"playerData") ?: response;
    id details = YTGet(proto, @"videoDetails");
    NSString *nativeID = YTGet(details, @"videoId");
    if (nativeID.length && ![nativeID isEqual:videoID]) return NO;
    if (!nativeID.length) {
        details = [NSClassFromString(@"YTIVideoDetails") new];
        if (!YTCopyFields(details, player[@"videoDetails"], @[@"videoId", @"title", @"author", @"lengthSeconds", @"channelId"])) return NO;
    }
    id stream = [NSClassFromString(@"YTIStreamingData") new];
    id format = [NSClassFromString(@"YTIFormatStream") new];
    id status = [NSClassFromString(@"YTIPlayabilityStatus") new];
    if (!stream || !format || !status) return NO;
    if (!YTSet(format, @"URL", json[@"url"]) ||
        !YTCopyFields(format, json, @[@"itag", @"mimeType", @"bitrate", @"averageBitrate", @"contentLength",
            @"lastModified", @"approxDurationMs", @"audioSampleRate", @"audioChannels"])) return NO;
    for (NSString *key in @[@"initRange", @"indexRange"]) {
        id range = [NSClassFromString(@"YTIRange") new];
        if (!YTCopyFields(range, json[key], @[@"start", @"end"]) || !YTSet(format, key, range)) return NO;
    }
    if (!YTSet(stream, @"adaptiveFormatsArray", [NSMutableArray arrayWithObject:format]) ||
        !YTSet(stream, @"expiresInSeconds", player[@"streamingData"][@"expiresInSeconds"] ?: @60)) return NO;
    // GPB's enum number is read from its descriptor, rather than assumed across app versions.
    id descriptor = [[status class] respondsToSelector:@selector(descriptor)] ?
        ((id (*)(id, SEL))objc_msgSend)([status class], @selector(descriptor)) : nil;
    id field = [descriptor respondsToSelector:NSSelectorFromString(@"fieldWithName:")] ?
        ((id (*)(id, SEL, id))objc_msgSend)(descriptor, NSSelectorFromString(@"fieldWithName:"), @"status") : nil;
    id enumeration = YTGet(field, @"enumDescriptor");
    int32_t ok = 0;
    SEL valueSelector = NSSelectorFromString(@"getValue:forEnumTextFormatName:");
    BOOL hasOK = [enumeration respondsToSelector:valueSelector] &&
        ((BOOL (*)(id, SEL, int32_t *, id))objc_msgSend)(enumeration, valueSelector, &ok, @"OK");
    if (!hasOK || !YTSet(status, @"status", @(ok)) || !YTSet(status, @"playableInBackground", @YES)) return NO;
    // Stage a complete copy first. Unsupported private APIs leave native playback intact.
    if (![proto conformsToProtocol:@protocol(NSCopying)]) return NO;
    id patched = [proto copy];
    if (!YTSet(patched, @"streamingData", stream) || !YTSet(patched, @"playabilityStatus", status) ||
        !YTSet(patched, @"videoDetails", details)) return NO;
    // Native music metadata, queue, lyrics, history, and player configuration stay attached to this response.
    // These old native credentials/stream tokens must not be used for the new public URL.
    for (NSString *key in @[@"playerAdsArray", @"adPlacementsArray", @"adSlotsArray"])
        YTSet(patched, key, [NSMutableArray array]);
    YTSet(patched, @"onesiePlayerServiceInfo", nil);
    if (proto == response) return NO; // A service returning a different response ABI is left untouched.
    Ivar ivar = class_getInstanceVariable([response class], "_playerData");
    if (!ivar || strcmp(ivar_getTypeEncoding(ivar), "@\"YTIPlayerResponse\"")) return NO;
    object_setIvar(response, ivar, patched);
    objc_setAssociatedObject(response, &YTResolvedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}

static NSString *YTRequestVideoID(id request) {
    id proto = YTGet(request, @"protoRequest") ?: YTGet(request, @"unserializedBody") ?: request;
    id videoID = YTGet(proto, @"videoId");
    return YTMUYouTubeVideoIDIsValid(videoID) ? videoID : nil;
}

static id YTResponseBlock(id request, void (^original)(id)) {
    NSString *videoID = YTRequestVideoID(request);
    if (!original || !videoID || !YTMURegularYouTubeEnabled()) return original;
    return [^(id response) {
        if (!YTMURegularYouTubeEnabled() || objc_getAssociatedObject(response, &YTResolvedKey) ||
            !YTGet(response, @"playerData")) {
            original(response); return;
        }
        // Resolve off the UI thread. Retaining this callback does not initiate a new native request,
        // so switching tracks keeps the app's own request cancellation/queue ownership intact.
        [[YTMURegularYouTube shared] resolveVideoID:videoID completion:^(NSDictionary *player, __unused NSError *error) {
            if (player && YTMURegularYouTubeEnabled()) YTMUApplyYouTubePlayer(response, player, videoID);
            original(response);
        }];
    } copy];
}

static id YTSyntheticResponse(NSDictionary *player, NSString *videoID) {
    id proto = [NSClassFromString(@"YTIPlayerResponse") new];
    id details = [NSClassFromString(@"YTIVideoDetails") new];
    NSDictionary *json = player[@"videoDetails"];
    if (![json isKindOfClass:NSDictionary.class] || ![json[@"videoId"] isEqual:videoID] ||
        !YTCopyFields(details, json, @[@"videoId", @"title", @"author", @"lengthSeconds", @"channelId"] ) ||
        !YTSet(proto, @"videoDetails", details)) return nil;
    Class cls = NSClassFromString(@"YTPlayerResponse");
    SEL initializer = NSSelectorFromString(@"initWithPlayerData:responseDate:offlineStateDate:mutableState:trailer:");
    Method method = class_getInstanceMethod(cls, initializer);
    if (!method || method_getNumberOfArguments(method) != 7) return nil;
    char type[32]; method_getReturnType(method, type, sizeof(type));
    if (strcmp(type, "@")) return nil;
    for (unsigned int i = 2; i < 6; i++) {
        method_getArgumentType(method, i, type, sizeof(type));
        if (strcmp(type, "@")) return nil;
    }
    method_getArgumentType(method, 6, type, sizeof(type));
    if (strcmp(type, "B")) return nil;
    // Use the family's designated initializer with an explicit ARC method type.
    // No cached Music response is needed when its server returned a transport error.
    id response = [[cls alloc] initWithPlayerData:proto responseDate:NSDate.date offlineStateDate:nil
        mutableState:[NSClassFromString(@"YTCachedPlayerResponseMutableState") new] trailer:NO];
    return YTMUApplyYouTubePlayer(response, player, videoID) ? response : nil;
}
static id YTErrorBlock(id request, void (^success)(id), void (^failure)(id)) {
    NSString *videoID = YTRequestVideoID(request);
    if (!success || !failure || !videoID || !YTMURegularYouTubeEnabled()) return failure;
    return [^(id originalError) {
        [[YTMURegularYouTube shared] resolveVideoID:videoID completion:^(NSDictionary *player, __unused NSError *error) {
            id replacement = player && YTMURegularYouTubeEnabled() ? YTSyntheticResponse(player, videoID) : nil;
            if (replacement) success(replacement); else failure(originalError);
        }];
    } copy];
}

static BOOL YTServiceABI(Method method, BOOL returnsObject) {
    if (!method || method_getNumberOfArguments(method) != 5) return NO;
    char type[32]; method_getReturnType(method, type, sizeof(type));
    if (strcmp(type, returnsObject ? "@" : "v")) return NO;
    for (unsigned int i = 2; i < 5; i++) {
        method_getArgumentType(method, i, type, sizeof(type));
        if (strcmp(type, i == 2 ? "@" : "@?")) return NO;
    }
    return YES;
}
static void YTHookService(Class cls, NSString *name, BOOL returnsObject) {
    SEL selector = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(cls, selector);
    if (!YTServiceABI(method, returnsObject)) return;
    IMP original = method_getImplementation(method);
    IMP replacement;
    if (returnsObject) {
        replacement = imp_implementationWithBlock(^id(id self, id request, id response, id error) {
            return ((id (*)(id, SEL, id, id, id))original)(self, selector, request,
                YTResponseBlock(request, response), YTErrorBlock(request, response, error));
        });
    } else {
        replacement = imp_implementationWithBlock(^(id self, id request, id response, id error) {
            ((void (*)(id, SEL, id, id, id))original)(self, selector, request,
                YTResponseBlock(request, response), YTErrorBlock(request, response, error));
        });
    }
    if (!class_addMethod(cls, selector, replacement, method_getTypeEncoding(method)))
        method_setImplementation(class_getInstanceMethod(cls, selector), replacement);
}
void YTMUInstallYouTubePlayback(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class service = NSClassFromString(@"YTPlayerService");
        YTHookService(service, @"makePlayerRequest:responseBlock:errorBlock:", NO);
        YTHookService(service, @"makePlaybackRequest:responseBlock:errorBlock:", YES);
        YTHookService(service, @"makePrefetchPlayerRequest:responseBlock:errorBlock:", NO);
    });
}
#ifndef YTMU_YOUTUBE_TEST
__attribute__((constructor)) static void YTInstall(void) {
    @autoreleasepool {
        // Match the actual executable; sideloaders may change the bundle identifier.
        if ([NSBundle.mainBundle.infoDictionary[@"CFBundleExecutable"] isEqual:@"YouTubeMusic"])
            YTMUInstallYouTubePlayback();
    }
}
#endif
