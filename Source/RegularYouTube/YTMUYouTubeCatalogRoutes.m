#import "YTMUYouTubeCatalogRoutes.h"
#import "YTMURegularYouTube.h"

NSURL *YTMUYouTubeCatalogURL(NSString *pivot) {
    if ([pivot isEqual:@"FEmusic_home"]) return [NSURL URLWithString:@"https://m.youtube.com/"];
    if ([pivot isEqual:@"FEmusic_library_landing"]) return [NSURL URLWithString:@"https://m.youtube.com/feed/library"];
    return nil;
}
BOOL YTMUYouTubeIsFirstPartyPage(NSURL *url) {
    if (![url.scheme.lowercaseString isEqual:@"https"] || url.user.length || url.password.length) return NO;
    NSString *host = url.host.lowercaseString;
    return [@[@"www.youtube.com", @"m.youtube.com", @"youtube.com", @"accounts.youtube.com", @"consent.youtube.com",
        @"accounts.google.com", @"myaccount.google.com", @"consent.google.com", @"www.google.com"] containsObject:host];
}
NSString *YTMUYouTubeVideoIDFromURL(NSURL *url) {
    if (!YTMUYouTubeIsFirstPartyPage(url) ||
        ![@[@"www.youtube.com", @"m.youtube.com", @"youtube.com"] containsObject:url.host.lowercaseString]) return nil;
    NSString *candidate;
    if ([url.path isEqual:@"/watch"]) {
        for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems)
            if ([item.name isEqual:@"v"]) { candidate = item.value; break; }
    } else {
        NSArray *parts = url.path.pathComponents;
        if (parts.count == 3 && [@[@"shorts", @"live"] containsObject:parts[1]]) candidate = parts[2];
    }
    return YTMUYouTubeVideoIDIsValid(candidate) ? candidate : nil;
}
