// Optional live public check. Never supplies or reads an account cookie.
#import <Foundation/Foundation.h>
#include "../../Source/YouTubeAuth/YTMUWebSession.m"
#include "../../Source/RegularYouTube/YTMURegularYouTube.m"
#include "../../Source/RegularYouTube/YTMUCatalogParser.m"
#include "../../Source/RegularYouTube/YTMUNativeCatalog.m"
int main(void) { @autoreleasepool {
    __block BOOL done = NO, passed = NO;
    [YTMUNativeCatalog.shared search:@"aespa official audio" completion:^(NSDictionary *page, NSError *error) {
        NSUInteger count = [page[@"tracks"] count]; passed = !error && count > 0;
        printf("Live public WEB search: %lu tracks, %s\n", (unsigned long)count, passed ? "PASS" : "FAIL");
        if (error) fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
        done = YES;
    }];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:30];
    while (!done && deadline.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    return passed ? 0 : 1;
} }
