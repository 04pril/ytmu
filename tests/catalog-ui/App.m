#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import "../../Source/YouTubeAuth/YTMUYouTubeLoginController.h"
#define main NativeCatalogFixtureUnitMain
#include "../../tests/youtube/native-catalog.m"
#undef main
#import "../../Source/RegularYouTube/YTMUYouTubeCatalogController.h"
static NSString *LastNativeVideo;
static __weak id LastNativeResponder;
@interface YTIWatchEndpoint : NSObject
@property NSString *videoId;
@end
@implementation YTIWatchEndpoint @end
@interface YTICommand : NSObject
@property YTIWatchEndpoint *watchEndpoint;
@end
@implementation YTICommand @end
@interface YTAccountScopedCommandResponderEvent : NSObject
@end
@implementation YTAccountScopedCommandResponderEvent
+ (id)eventForActiveIdentityInGlobalScopeWithCommand:(YTICommand *)command fromView:(id)view displayTitle:(id)title firstResponder:(id)responder { LastNativeVideo=command.watchEndpoint.videoId; LastNativeResponder=responder; return [self new]; }
- (BOOL)sendWithStrictHandling:(BOOL)strict { return YES; }
@end
@interface YTMBrowseResponseViewController : UIViewController @end
@implementation YTMBrowseResponseViewController @end
@interface YTMBrowseViewController : UIViewController
@property NSString *identifier;
@end
@implementation YTMBrowseViewController
- (void)viewDidLoad {
    [super viewDidLoad]; self.view.backgroundColor=UIColor.systemBackgroundColor;
    YTMBrowseResponseViewController *response=[YTMBrowseResponseViewController new]; [self addChildViewController:response];
    response.view.frame=self.view.bounds; response.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight; [self.view addSubview:response.view]; [response didMoveToParentViewController:self];
    YTMUAttachNativeCatalog(self,self.identifier);
}
@end
@interface PreviewScene : UIResponder <UIWindowSceneDelegate>
@property UIWindow *window;
@end
@interface PreviewDelegate : UIResponder <UIApplicationDelegate>
@property UIWindow *window;
@property IdentityProvider *provider;
@property YTMUNativeCatalog *catalog;
@end
@implementation PreviewDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.provider=[IdentityProvider new]; Account *account=[Account new]; account.userID=@"ytmu-preview-fixture"; account.dataSyncID=@"account-fixture||brand-fixture"; account.authorization=[AccountAuthorization new]; self.provider.activeIdentity=account;
    NSURLSessionConfiguration *configuration=NSURLSessionConfiguration.ephemeralSessionConfiguration; configuration.protocolClasses=@[CatalogProtocol.class];
    self.catalog=[[YTMUNativeCatalog alloc] initWithSession:[NSURLSession sessionWithConfiguration:configuration] identityProvider:self.provider];
    self.catalog.webSessions[self.catalog.accountKey]=FixtureSession();
    Method shared=class_getClassMethod(YTMUNativeCatalog.class,@selector(shared)); method_setImplementation(shared,imp_implementationWithBlock(^id(id cls){return self.catalog;}));
    [NSUserDefaults.standardUserDefaults setObject:@{@"YTMUltimateIsEnabled":@YES,@"regularYouTubePlayback":@YES} forKey:@"YTMUltimate"];
    [self.catalog rememberTrack:YTMUCatalogParseRows(@{@"contents":@[Video(@"abcdefghijk",@"가수 - Topic")]},NO).firstObject];
    return YES;
}
- (UISceneConfiguration *)application:(UIApplication *)application configurationForConnectingSceneSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    UISceneConfiguration *config = [[UISceneConfiguration alloc] initWithName:@"Default" sessionRole:session.role]; config.delegateClass = PreviewScene.class; return config;
}
@end
@implementation PreviewScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window=[[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene]; self.window.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
    UIViewController *base=[UIViewController new]; base.view.backgroundColor=UIColor.systemBackgroundColor; self.window.rootViewController=base; [self.window makeKeyAndVisible];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{[self capturePage:@"FEmusic_home" name:@"home"];});
}
- (void)capturePage:(NSString *)identifier name:(NSString *)name {
    YTMBrowseViewController *host=[YTMBrowseViewController new]; host.identifier=identifier; host.view.frame=CGRectMake(0,0,390,760); [host.view layoutIfNeeded];
    [self.window.rootViewController addChildViewController:host]; [self.window.rootViewController.view addSubview:host.view]; [host didMoveToParentViewController:self.window.rootViewController];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        host.view.frame=CGRectMake(0,0,390,760); [host.view setNeedsLayout]; [host.view layoutIfNeeded];
        UIViewController *response=host.childViewControllers.firstObject; YTMUYouTubeCatalogController *native=(id)response.childViewControllers.firstObject;
        NSCAssert([native isKindOfClass:YTMUYouTubeCatalogController.class],@"native content is embedded in the existing browse controller");
        NSArray *sections=[native valueForKey:@"sections"]; NSUInteger count=0;for(NSDictionary *section in sections)count += [section[@"rows"] count]; NSCAssert(count>0,@"native rows must load before screenshot");
        UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:host.view.bounds.size]; UIImage *image=[renderer imageWithActions:^(UIGraphicsImageRendererContext *context){[host.view drawViewHierarchyInRect:host.view.bounds afterScreenUpdates:YES];}];
        NSString *path=[NSString stringWithFormat:@"/tmp/ytmu-native-%@.png",name]; [UIImagePNGRepresentation(image) writeToFile:path atomically:YES];
        [native tableView:[native valueForKey:@"table"] didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        NSCAssert([LastNativeVideo isEqual:@"abcdefghijk"] && LastNativeResponder==host,@"track selection uses the account-scoped native player event");
        if([name isEqual:@"home"]) {
            [(UISearchBar *)[native valueForKey:@"search"] setText:@"검색"];
            [native setValue:@[@{@"key":@"search",@"title":@"검색 결과",@"rows":@[]}] forKey:@"sections"];
            [native refreshIfAccountChanged];
            NSCAssert([[native valueForKey:@"sections"] count]==1,@"layout refresh must not append recents to search results");
        }
        [native.view removeFromSuperview];
        YTMUAttachNativeCatalog(host,identifier);
        NSCAssert(native.view.superview==response.view && native.parentViewController==response,@"restore native content after the app rebuilds its response view");
        YTMUAttachNativeCatalog(host,@"FEmusic_explore");
        NSCAssert(response.childViewControllers.count==0,@"other native tabs never retain the music overlay");
        NSLog(@"NATIVE_UI_PASS %@: %lu rows, embedded native table, image=%@",name,(unsigned long)count,path);
        [host willMoveToParentViewController:nil]; [host.view removeFromSuperview]; [host removeFromParentViewController];
        if([name isEqual:@"home"]) [self capturePage:@"FEmusic_library_landing" name:@"library"]; else {
            YTMUYouTubeLoginController *login = [YTMUYouTubeLoginController new];
            [self.window.rootViewController presentViewController:[[UINavigationController alloc] initWithRootViewController:login] animated:NO completion:nil];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{
                WKWebView *web = [login valueForKey:@"web"];
                NSCAssert([web isKindOfClass:WKWebView.class], @"WebKit is limited to the explicit account connection screen");
                NSCAssert(![(UIBarButtonItem *)[login valueForKey:@"confirm"] isEnabled], @"connection cannot be accepted before YouTube login finishes");
                NSCAssert([web.URL.host isEqual:@"accounts.google.com"] && !web.isLoading && web.title.length, @"Google sign-in page loads with the Laya Safari agent");
                NSLog(@"AUTH_UI_PASS: Google sign-in page loaded; no credentials entered, no private library tested"); exit(0);
            });
        }
    });
}
@end
int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(PreviewDelegate.class));}}
