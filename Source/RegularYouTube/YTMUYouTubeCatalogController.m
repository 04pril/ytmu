#import "YTMUYouTubeCatalogController.h"
#import "YTMUYouTubeCatalogRoutes.h"
#import <objc/message.h>
#import <objc/runtime.h>

static __weak id CatalogNativeResponder;

static NSString *CatalogText(NSString *ko, NSString *en) {
    return [NSLocale.preferredLanguages.firstObject hasPrefix:@"ko"] ? ko : en;
}

// WKUserContentController retains its handlers; forward weakly so closing this
// screen releases the web view and its authenticated browsing session object.
@interface YTMUCatalogMessageProxy : NSObject <WKScriptMessageHandler>
@property (nonatomic, weak) id<WKScriptMessageHandler> target;
@end
@implementation YTMUCatalogMessageProxy
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    [self.target userContentController:controller didReceiveScriptMessage:message];
}
@end

@interface YTMUYouTubeCatalogController ()
@property NSURL *initialURL;
@property WKWebView *webView;
@property UIActivityIndicatorView *spinner;
@property UILabel *errorLabel;
@property UIButton *retryButton;
@property BOOL openingPlayer;
@end

@implementation YTMUYouTubeCatalogController
- (instancetype)initWithURL:(NSURL *)url {
    if ((self = [super init])) _initialURL = url;
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.title = CatalogText(@"YouTube 홈 · 보관함", @"YouTube Home & Library");
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(reload)];
    WKWebViewConfiguration *configuration = [WKWebViewConfiguration new];
    configuration.websiteDataStore = WKWebsiteDataStore.defaultDataStore;
    configuration.allowsInlineMediaPlayback = YES;
    YTMUCatalogMessageProxy *proxy = [YTMUCatalogMessageProxy new];
    proxy.target = self;
    [configuration.userContentController addScriptMessageHandler:proxy name:@"ytmuVideo"];
    // YouTube uses in-page navigation. Capture actual video links before its SPA
    // changes history without issuing a WKNavigationAction.
    NSString *script = @"(() => {"
        "if (!['m.youtube.com','www.youtube.com','youtube.com'].includes(location.hostname)) return;"
        "document.addEventListener('click', e => {"
        "const a = e.target.closest && e.target.closest('a[href]'); if (!a) return;"
        "let u; try { u = new URL(a.href, location.href); } catch (_) { return; }"
        "if (u.protocol !== 'https:' || !['m.youtube.com','www.youtube.com','youtube.com'].includes(u.hostname)) return;"
        "const match = /^\\/(shorts|live)\\/([^/]+)$/.exec(u.pathname);"
        "const id = u.pathname === '/watch' ? u.searchParams.get('v') : (match && match[2]);"
        "if (!id || !/^[A-Za-z0-9_-]{11}$/.test(id)) return;"
        "e.preventDefault(); e.stopImmediatePropagation(); window.webkit.messageHandlers.ytmuVideo.postMessage(u.href);"
        "}, true); })();";
    [configuration.userContentController addUserScript:[[WKUserScript alloc] initWithSource:script injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
    // Browsing and Google sign-in remain first-party. No passwords or account
    // cookies are read, exported, or given to the guest audio resolver.
    self.webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:configuration];
    self.webView.customUserAgent = @"Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.7 Mobile/15E148 Safari/604.1";
    self.webView.navigationDelegate = self;
    self.webView.UIDelegate = self;
    self.webView.allowsBackForwardNavigationGestures = YES;
    self.webView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.webView];
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.hidesWhenStopped = YES;
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.spinner];
    self.errorLabel = [UILabel new];
    self.errorLabel.numberOfLines = 0;
    self.errorLabel.textAlignment = NSTextAlignmentCenter;
    self.errorLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.errorLabel.hidden = YES;
    [self.view addSubview:self.errorLabel];
    self.retryButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.retryButton setTitle:CatalogText(@"다시 시도", @"Try again") forState:UIControlStateNormal];
    [self.retryButton addTarget:self action:@selector(reload) forControlEvents:UIControlEventTouchUpInside];
    self.retryButton.hidden = YES;
    self.retryButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.retryButton];
    [NSLayoutConstraint activateConstraints:@[
        [self.webView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.webView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.webView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.webView.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [self.spinner.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.spinner.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [self.errorLabel.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.errorLabel.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [self.errorLabel.widthAnchor constraintLessThanOrEqualToAnchor:self.view.widthAnchor constant:-48],
        [self.retryButton.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.retryButton.topAnchor constraintEqualToAnchor:self.errorLabel.bottomAnchor constant:12]
    ]];
    UIBarButtonItem *back = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"chevron.left"] style:UIBarButtonItemStylePlain target:self action:@selector(back)];
    UIBarButtonItem *home = [[UIBarButtonItem alloc] initWithTitle:CatalogText(@"홈", @"Home") style:UIBarButtonItemStylePlain target:self action:@selector(home)];
    UIBarButtonItem *library = [[UIBarButtonItem alloc] initWithTitle:CatalogText(@"보관함", @"Library") style:UIBarButtonItemStylePlain target:self action:@selector(library)];
    UIBarButtonItem *playlists = [[UIBarButtonItem alloc] initWithTitle:CatalogText(@"재생목록", @"Playlists") style:UIBarButtonItemStylePlain target:self action:@selector(playlists)];
    UIBarButtonItem *login = [[UIBarButtonItem alloc] initWithTitle:CatalogText(@"계정", @"Account") style:UIBarButtonItemStylePlain target:self action:@selector(login)];
    UIBarButtonItem *(^space)(void) = ^{ return [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil]; };
    self.toolbarItems = @[back, space(), home, space(), library, space(), playlists, space(), login];
    [self.navigationController setToolbarHidden:NO animated:NO];
    [self openURL:self.initialURL];
}
- (void)openURL:(NSURL *)url {
    if (!YTMUYouTubeIsFirstPartyPage(url)) return;
    self.initialURL = url;
    if (!self.isViewLoaded) return;
    self.errorLabel.hidden = YES;
    self.retryButton.hidden = YES;
    [self.spinner startAnimating];
    [self.webView loadRequest:[NSURLRequest requestWithURL:url]];
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)reload { [self openURL:self.webView.URL ?: self.initialURL]; }
- (void)back { if (self.webView.canGoBack) [self.webView goBack]; else [self home]; }
- (void)home { [self openURL:YTMUYouTubeCatalogURL(@"FEmusic_home")]; }
- (void)library { [self openURL:YTMUYouTubeCatalogURL(@"FEmusic_library_landing")]; }
- (void)playlists { [self openURL:[NSURL URLWithString:@"https://m.youtube.com/feed/playlists"]]; }
- (void)login {
    [self openURL:[NSURL URLWithString:@"https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fm.youtube.com%2Ffeed%2Flibrary"]];
}
- (BOOL)playURL:(NSURL *)url {
    NSString *videoID = YTMUYouTubeVideoIDFromURL(url);
    if (!videoID || self.openingPlayer) return self.openingPlayer;
    id responder = self.nativeResponder;
    Class eventClass = NSClassFromString(@"YTAccountScopedCommandResponderEvent");
    SEL factory = NSSelectorFromString(@"eventForActiveIdentityInGlobalScopeWithCommand:fromView:displayTitle:firstResponder:");
    Method method = class_getClassMethod(eventClass, factory);
    if (!responder || !method || method_getNumberOfArguments(method) != 6) return NO;
    char type[32]; method_getReturnType(method, type, sizeof(type));
    if (strcmp(type, "@")) return NO;
    for (unsigned int i = 2; i < 6; i++) {
        method_getArgumentType(method, i, type, sizeof(type));
        if (strcmp(type, "@")) return NO;
    }
    id endpoint = [NSClassFromString(@"YTIWatchEndpoint") new];
    id command = [NSClassFromString(@"YTICommand") new];
    if (![endpoint respondsToSelector:NSSelectorFromString(@"setVideoId:")] ||
        ![command respondsToSelector:NSSelectorFromString(@"setWatchEndpoint:")]) return NO;
    [endpoint setValue:videoID forKey:@"videoId"];
    // A Music watch-next request for a regular YouTube playlist may be region
    // gated too. Start the chosen video directly instead of inventing a queue.
    [command setValue:endpoint forKey:@"watchEndpoint"];
    id event = ((id (*)(id, SEL, id, id, id, id))objc_msgSend)(eventClass, factory, command, self.view, nil, responder);
    SEL send = NSSelectorFromString(@"sendWithStrictHandling:");
    Method sendMethod = class_getInstanceMethod([event class], send);
    if (!sendMethod || method_getNumberOfArguments(sendMethod) != 3) return NO;
    method_getReturnType(sendMethod, type, sizeof(type)); if (strcmp(type, "B")) return NO;
    method_getArgumentType(sendMethod, 2, type, sizeof(type)); if (strcmp(type, "B")) return NO;
    // A missing responder handler must leave the selected video usable on the
    // regular YouTube page rather than dismissing back to the regional error.
    BOOL handled = ((BOOL (*)(id, SEL, BOOL))objc_msgSend)(event, send, NO);
    if (!handled) return NO;
    self.openingPlayer = YES;
    [self dismissViewControllerAnimated:YES completion:^{ self.openingPlayer = NO; }];
    return YES;
}
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    NSString *origin = message.frameInfo.securityOrigin.host.lowercaseString;
    if (!message.frameInfo.mainFrame || ![@[@"m.youtube.com", @"www.youtube.com", @"youtube.com"] containsObject:origin] ||
        ![message.body isKindOfClass:NSString.class]) return;
    NSURL *url = [NSURL URLWithString:message.body];
    if (YTMUYouTubeVideoIDFromURL(url) && ![self playURL:url]) [self openURL:url];
}
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision {
    NSURL *url = action.request.URL;
    if (action.targetFrame && !action.targetFrame.mainFrame) { decision(WKNavigationActionPolicyAllow); return; }
    if ([url.absoluteString isEqual:@"about:blank"]) { decision(WKNavigationActionPolicyAllow); return; }
    if (!YTMUYouTubeIsFirstPartyPage(url)) {
        // Keep Google authentication and browsing in this cookie store. Never
        // auto-open app links, arbitrary schemes, or a credential lookalike.
        decision(WKNavigationActionPolicyCancel); return;
    }
    if (action.navigationType == WKNavigationTypeLinkActivated && [self playURL:url]) {
        decision(WKNavigationActionPolicyCancel); return;
    }
    decision(WKNavigationActionPolicyAllow);
}
- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features {
    if (!action.targetFrame && YTMUYouTubeIsFirstPartyPage(action.request.URL)) {
        if (![self playURL:action.request.URL]) [self openURL:action.request.URL];
    }
    return nil;
}
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    [self.spinner stopAnimating];
}
- (void)navigationFailed:(NSError *)error {
    if (error.code == NSURLErrorCancelled) return;
    [self.spinner stopAnimating];
    self.errorLabel.text = CatalogText(@"YouTube를 불러오지 못했습니다. 연결을 확인하고 다시 시도해 주세요.", @"Could not load YouTube. Check your connection and try again.");
    self.errorLabel.hidden = NO;
    self.retryButton.hidden = NO;
}
- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error { [self navigationFailed:error]; }
- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error { [self navigationFailed:error]; }
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView { [self reload]; }
@end

void YTMUShowYouTubeCatalog(UIViewController *presenter, NSString *pivot, id responder) {
    NSURL *url = YTMUYouTubeCatalogURL(pivot);
    if (!url) return;
    if (responder) CatalogNativeResponder = responder;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *top = presenter.view.window.rootViewController;
        if (!top) return;
        while (top.presentedViewController) top = top.presentedViewController;
        if ([top isKindOfClass:UINavigationController.class]) {
            UIViewController *visible = [(UINavigationController *)top topViewController];
            if ([visible isKindOfClass:YTMUYouTubeCatalogController.class]) {
                [(YTMUYouTubeCatalogController *)visible openURL:url]; return;
            }
        }
        if (top.isBeingPresented || top.isBeingDismissed) return;
        YTMUYouTubeCatalogController *catalog = [[YTMUYouTubeCatalogController alloc] initWithURL:url];
        catalog.nativeResponder = responder ?: CatalogNativeResponder;
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:catalog];
        navigation.modalPresentationStyle = UIModalPresentationFullScreen;
        [top presentViewController:navigation animated:YES completion:nil];
    });
}
