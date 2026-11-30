#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

@interface YTMUYouTubeCatalogController : UIViewController <WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler>
@property (nonatomic, weak) id nativeResponder;
- (instancetype)initWithURL:(NSURL *)url;
- (void)openURL:(NSURL *)url;
@end

void YTMUShowYouTubeCatalog(UIViewController *presenter, NSString *pivot, id nativeResponder);
