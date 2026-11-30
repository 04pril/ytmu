#import "YTMUYouTubeLoginController.h"
#import "YTMUWebSession.h"
#import "../RegularYouTube/YTMUNativeCatalog.h"
#import <WebKit/WebKit.h>
static NSString *L(NSString *ko, NSString *en) { return [NSLocale.preferredLanguages.firstObject hasPrefix:@"ko"] ? ko : en; }
@interface YTMUYouTubeLoginController () <WKNavigationDelegate>
@property WKWebView *web;
@property UILabel *status;
@property UIBarButtonItem *confirm;
@property NSString *account;
@property BOOL checking;
@end
@implementation YTMUYouTubeLoginController
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = L(@"YouTube 계정 연결", @"Connect YouTube"); self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.account = YTMUNativeCatalog.shared.accountKey;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(close)];
    self.confirm = [[UIBarButtonItem alloc] initWithTitle:L(@"이 계정 사용", @"Use this account") style:UIBarButtonItemStyleDone target:self action:@selector(capture)]; self.confirm.enabled = NO; self.navigationItem.rightBarButtonItem = self.confirm;
    self.status = [UILabel new]; self.status.numberOfLines = 0; self.status.font = [UIFont systemFontOfSize:14];
    self.status.text = L(@"목록을 불러올 YouTube 계정으로 로그인한 뒤 ‘이 계정 사용’을 눌러 주세요.", @"Sign in to the YouTube account for your library, then tap Use this account.");
    WKWebViewConfiguration *config = [WKWebViewConfiguration new]; config.websiteDataStore = WKWebsiteDataStore.defaultDataStore;
    self.web = [[WKWebView alloc] initWithFrame:CGRectZero configuration:config]; self.web.navigationDelegate = self;
    self.web.customUserAgent = @"Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.7 Mobile/15E148 Safari/604.1";
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.status, self.web]]; stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 12; stack.translatesAutoresizingMaskIntoConstraints = NO; [self.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor], [stack.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor], [stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12], [stack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12]]];
    [self.web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://accounts.google.com/ServiceLogin?service=youtube&prompt=select_account&continue=https%3A%2F%2Fwww.youtube.com%2F"]]];
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision {
    NSURL *url = action.request.URL; NSString *host = url.host.lowercaseString;
    BOOL allowed = [url.scheme isEqual:@"https"] && ([host isEqual:@"google.com"] || [host hasSuffix:@".google.com"] ||
        [host isEqual:@"youtube.com"] || [host hasSuffix:@".youtube.com"] || [host isEqual:@"google.co.kr"] || [host hasSuffix:@".google.co.kr"]);
    decision(allowed ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    if ([webView.URL.host isEqual:@"m.youtube.com"]) {
        [webView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://www.youtube.com/?app=desktop"]]]; return;
    }
    self.confirm.enabled = [webView.URL.host isEqual:@"www.youtube.com"] && !self.checking;
}
- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (error.code != NSURLErrorCancelled) self.status.text = L(@"로그인 화면을 불러오지 못했습니다. 닫은 뒤 다시 연결해 주세요.", @"Could not load sign-in. Close and reconnect.");
}
- (void)capture {
    if (self.checking || ![self.web.URL.host isEqual:@"www.youtube.com"]) return;
    if (![self.account isEqual:YTMUNativeCatalog.shared.accountKey]) { self.status.text = L(@"앱 계정이 바뀌었습니다. 닫은 뒤 다시 연결해 주세요.", @"App account changed. Close and reconnect."); return; }
    self.checking = YES; self.confirm.enabled = NO;
    NSString *probe = @"JSON.stringify((function(){if(!window.ytcfg||!ytcfg.get)return null;var r={loggedIn:String(!!ytcfg.get('LOGGED_IN'))};var keys={pageId:'DELEGATED_SESSION_ID',dataSyncId:'DATASYNC_ID',authUser:'SESSION_INDEX',visitorData:'VISITOR_DATA',clientVersion:'INNERTUBE_CLIENT_VERSION',clientName:'INNERTUBE_CLIENT_NAME'};Object.keys(keys).forEach(function(k){var v=ytcfg.get(keys[k]);if(v!==undefined&&v!==null&&v!=='')r[k]=String(v);});return r;})())";
    self.status.text = L(@"계정의 재생목록 접근을 확인하고 있습니다…", @"Checking access to your playlists…");
    [self.web evaluateJavaScript:probe completionHandler:^(id value, NSError *error) {
        NSDictionary *config = [value isKindOfClass:NSString.class] ? [NSJSONSerialization JSONObjectWithData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
        [self.web.configuration.websiteDataStore.httpCookieStore getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
            NSDictionary *session = [config isKindOfClass:NSDictionary.class] ? YTMUWebSessionCapture(cookies, config) : nil;
            if (!session || ![self.account isEqual:YTMUNativeCatalog.shared.accountKey]) { self.checking = NO; self.confirm.enabled = YES; self.status.text = L(@"YouTube 로그인을 완료한 뒤 다시 눌러 주세요.", @"Finish signing in to YouTube, then try again."); return; }
            [YTMUNativeCatalog.shared connectWebSession:session completion:^(NSDictionary *page, NSError *failure) {
                self.checking = NO; self.confirm.enabled = YES;
                if (failure) { self.status.text = failure.localizedDescription; return; }
                [self dismissViewControllerAnimated:YES completion:self.connected];
            }];
        }];
    }];
}
@end
