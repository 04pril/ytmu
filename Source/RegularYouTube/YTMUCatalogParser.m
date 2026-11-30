#import "YTMUNativeCatalog.h"
#import "YTMURegularYouTube.h"

static NSDictionary *CDict(id value) { return [value isKindOfClass:NSDictionary.class] ? value : @{}; }
static NSString *CText(id value) {
    if ([value isKindOfClass:NSString.class]) return value;
    NSDictionary *d = CDict(value);
    for (NSString *key in @[@"simpleText", @"content"]) if ([d[key] isKindOfClass:NSString.class]) return d[key];
    if ([d[@"runs"] isKindOfClass:NSArray.class]) {
        NSMutableString *text = [NSMutableString string];
        for (id run in d[@"runs"]) if ([CDict(run)[@"text"] isKindOfClass:NSString.class]) [text appendString:run[@"text"]];
        return text;
    }
    return @"";
}
static NSString *CFind(id node, NSString *key, NSUInteger depth) {
    if (depth > 18) return nil;
    if ([node isKindOfClass:NSDictionary.class]) {
        NSString *text = CText(node[key]);
        if (text.length) return text;
        for (NSString *child in node) {
            if ([@[@"menu", @"menuOnTap", @"loggingDirectives", @"trackingParams"] containsObject:child]) continue;
            NSString *found = CFind(node[child], key, depth + 1); if (found) return found;
        }
    } else if ([node isKindOfClass:NSArray.class]) {
        for (id child in node) { NSString *found = CFind(child, key, depth + 1); if (found) return found; }
    }
    return nil;
}
static NSString *CThumbnail(id node, NSUInteger depth) {
    if (depth > 10) return nil;
    if ([node isKindOfClass:NSDictionary.class]) {
        NSString *raw = CDict(node)[@"url"];
        NSURL *url = [raw isKindOfClass:NSString.class] ? [NSURL URLWithString:raw] : nil;
        if ([url.scheme isEqual:@"https"] && !url.user.length && !url.password.length &&
            ([@[@"i.ytimg.com", @"i9.ytimg.com", @"yt3.ggpht.com", @"yt3.googleusercontent.com"] containsObject:url.host.lowercaseString])) return raw;
        for (id value in [node allValues]) { NSString *found = CThumbnail(value, depth + 1); if (found) return found; }
    } else if ([node isKindOfClass:NSArray.class]) {
        for (id child in [node reverseObjectEnumerator]) { NSString *found = CThumbnail(child, depth + 1); if (found) return found; }
    }
    return nil;
}
static NSDictionary *CRow(NSDictionary *node, BOOL playlist) {
    NSString *identifier = CText(node[playlist ? @"playlistId" : @"videoId"]);
    if (!identifier.length) identifier = CFind(node[@"onTap"] ?: node[@"navigationEndpoint"], playlist ? @"playlistId" : @"videoId", 0);
    if (playlist && !identifier.length) {
        NSString *browse = CFind(node[@"onTap"] ?: node[@"navigationEndpoint"], @"browseId", 0);
        if ([browse hasPrefix:@"VL"]) identifier = [browse substringFromIndex:2];
    }
    if (!identifier.length) identifier = CFind(node, playlist ? @"playlistId" : @"videoId", 0);
    NSString *contentID = CText(node[@"contentId"]);
    if (!identifier.length && contentID.length) identifier = contentID;
    if (playlist) {
        if ([identifier hasPrefix:@"VL"]) identifier = [identifier substringFromIndex:2];
        if (identifier.length < 2 || identifier.length > 128 || [identifier rangeOfCharacterFromSet:
            [[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-"] invertedSet]].location != NSNotFound) return nil;
    } else if (!YTMUYouTubeVideoIDIsValid(identifier)) return nil;
    NSDictionary *video = CDict(node[@"videoData"]);
    NSDictionary *metadata = CDict(video[@"metadata"] ?: node[@"metadata"]);
    NSString *title = CText(node[@"title"] ?: node[@"headline"] ?: metadata[@"title"]);
    NSArray *columns = [node[@"flexColumns"] isKindOfClass:NSArray.class] ? node[@"flexColumns"] : @[];
    if (!title.length && columns.count) title = CText(CDict(CDict(columns[0])[@"musicResponsiveListItemFlexColumnRenderer"])[@"text"]);
    if (!title.length) title = CFind(node, @"videoTitle", 0) ?: CFind(node, @"title", 0);
    if (!title.length) return nil;
    NSString *artist = CText(metadata[@"byline"] ?: node[@"shortBylineText"] ?: node[@"ownerText"] ?: node[@"longBylineText"]);
    if (!artist.length && columns.count > 1) artist = CText(CDict(CDict(columns[1])[@"musicResponsiveListItemFlexColumnRenderer"])[@"text"]);
    if (!artist.length) artist = CFind(node, @"ownerDisplayName", 0) ?: @"";
    NSString *duration = CText(node[@"lengthText"]);
    if (!duration.length) duration = CFind(node, @"timestampText", 0) ?: @"";
    NSString *thumbnail = CThumbnail(node[@"thumbnail"] ?: node[@"thumbnails"] ?: video[@"thumbnail"] ?: node[@"contentImage"], 0);
    NSString *type = CFind(node, @"musicVideoType", 0) ?: @"";
    return @{@"id":identifier, @"kind":playlist ? @"playlist" : @"track", @"title":title,
        @"artist":artist, @"duration":duration, @"art":thumbnail ?: @"", @"musicType":type};
}
static void CCollect(id node, BOOL playlists, NSMutableArray *rows, NSMutableSet *seen, NSUInteger depth) {
    if (depth > 35 || rows.count >= 300) return;
    if ([node isKindOfClass:NSDictionary.class]) {
        for (NSString *ad in @[@"adSlotRenderer", @"adPlacementRenderer", @"searchPyvRenderer", @"inFeedAdLayoutRenderer"])
            if (node[ad]) return;
        NSDictionary *contextData = CDict(node[@"videoWithContextData"]);
        if (contextData.count) {
            BOOL isPlaylist = [CDict(CDict(contextData[@"videoData"])[@"thumbnail"])[@"isPlaylist"] boolValue];
            if (isPlaylist == playlists) {
                NSDictionary *row = CRow(contextData, playlists);
                if (row && ![seen containsObject:row[@"id"]]) { [rows addObject:row]; [seen addObject:row[@"id"]]; }
            }
            return;
        }
        NSArray *keys = playlists ? @[@"playlistRenderer", @"gridPlaylistRenderer", @"compactPlaylistRenderer", @"playlistWithContextRenderer", @"playlistData", @"compactPlaylistData"] :
            @[@"videoRenderer", @"compactVideoRenderer", @"playlistVideoRenderer", @"gridVideoRenderer", @"videoWithContextRenderer", @"compactVideoData", @"musicResponsiveListItemRenderer"];
        for (NSString *key in keys) {
            if (![node[key] isKindOfClass:NSDictionary.class]) continue;
            NSDictionary *row = CRow(node[key], playlists);
            if (row && ![seen containsObject:row[@"id"]]) { [rows addObject:row]; [seen addObject:row[@"id"]]; }
            return;
        }
        NSDictionary *lockup = CDict(node[@"lockupViewModel"]);
        BOOL isPlaylist = [CText(lockup[@"contentType"]) containsString:@"PLAYLIST"];
        if (lockup.count && isPlaylist == playlists) {
            NSDictionary *row = CRow(lockup, playlists);
            if (row && ![seen containsObject:row[@"id"]]) { [rows addObject:row]; [seen addObject:row[@"id"]]; }
            return;
        }
        for (NSString *key in node) {
            if ([@[@"menu", @"menuOnTap", @"header", @"microformat", @"trackingParams", @"frameworkUpdates"] containsObject:key]) continue;
            CCollect(node[key], playlists, rows, seen, depth + 1);
        }
    } else if ([node isKindOfClass:NSArray.class]) for (id child in node) CCollect(child, playlists, rows, seen, depth + 1);
}
NSArray<NSDictionary *> *YTMUCatalogParseRows(NSDictionary *json, BOOL playlists) {
    NSMutableArray *rows = [NSMutableArray array];
    CCollect(json, playlists, rows, [NSMutableSet set], 0);
    return rows;
}
static NSString *CNext(id node, NSUInteger depth) {
    if (depth > 35) return nil;
    if ([node isKindOfClass:NSDictionary.class]) {
        id item = node[@"continuationItemRenderer"] ?: node[@"continuationItemViewModel"];
        NSString *token = item ? CFind(item, @"token", 0) : CText(CDict(node[@"nextContinuationData"])[@"continuation"]);
        if (token.length) return token;
        for (NSString *key in node) {
            if ([@[@"header", @"menu", @"menuOnTap", @"responseContext", @"chipCloudRenderer"] containsObject:key]) continue;
            NSString *found = CNext(node[key], depth + 1); if (found) return found;
        }
    } else if ([node isKindOfClass:NSArray.class]) for (id child in node) { NSString *found = CNext(child, depth + 1); if (found) return found; }
    return nil;
}
NSString *YTMUCatalogContinuation(NSDictionary *json) {
    return CNext(json, 0);
}
static NSDictionary *CSaved(id node, NSUInteger depth) {
    if (depth > 35) return nil;
    if ([node isKindOfClass:NSDictionary.class]) {
        NSDictionary *chip = CDict(node[@"chipCloudChipRenderer"]);
        if ([CText(chip[@"text"]) caseInsensitiveCompare:@"Saved"] == NSOrderedSame && ![chip[@"isSelected"] boolValue]) {
            NSString *token = CFind(chip, @"token", 0);
            if (token.length) return @{@"continuation":token};
            NSString *browse = CFind(chip, @"browseId", 0), *params = CFind(chip, @"params", 0);
            if ([browse isEqual:@"FEplaylist_aggregation"] && params.length) return @{@"browseId":browse, @"params":params};
        }
        for (id value in [node allValues]) { NSDictionary *found = CSaved(value, depth + 1); if (found) return found; }
    } else if ([node isKindOfClass:NSArray.class]) for (id value in node) { NSDictionary *found = CSaved(value, depth + 1); if (found) return found; }
    return nil;
}
NSDictionary *YTMUCatalogSavedFilter(NSDictionary *json) { return CSaved(json[@"contents"], 0); }
