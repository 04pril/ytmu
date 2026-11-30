#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "RegularYouTube/YTMUNativeCatalog.h"
#import "RegularYouTube/YTMURegularYouTube.h"
#import "RegularYouTube/YTMUYouTubeCatalogController.h"
#import "Headers/YTPivotBarViewController.h"
#import "Headers/YTMBrowseViewController.h"
#import "Headers/YTPlayerViewController.h"
@interface YTIdentityControllerImpl : NSObject @end
@interface YTMBrowseResponseViewController : UIViewController @end
static const char CatalogBrowseIDKey;
static id CatalogValue(id object, NSString *key) {
    if (![object respondsToSelector:NSSelectorFromString(key)]) return nil;
    @try { return [object valueForKey:key]; } @catch (__unused NSException *error) { return nil; }
}
static NSString *CatalogBrowseID(id host) {
    NSString *identifier = objc_getAssociatedObject(host, &CatalogBrowseIDKey);
    if (!identifier) identifier = CatalogValue(CatalogValue(CatalogValue(host, @"navigationEndpoint"), @"browseEndpoint"), @"browseId");
    return [identifier isKindOfClass:NSString.class] ? identifier : nil;
}
static void AttachCatalog(UIViewController *host) { YTMUAttachNativeCatalog(host, CatalogBrowseID(host)); }
static void AttachVisibleCatalogs(UIViewController *controller, NSUInteger depth) {
    if (!controller || depth > 12) return;
    if ([controller isKindOfClass:NSClassFromString(@"YTMBrowseViewController")]) AttachCatalog(controller);
    for (UIViewController *child in controller.childViewControllers) AttachVisibleCatalogs(child, depth + 1);
}
static void RefreshCatalogsAfterSelection(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        id navigation = CatalogValue(UIApplication.sharedApplication.delegate, @"navigation");
        UIViewController *visible = CatalogValue(navigation, @"visibleViewController");
        if (!visible) visible = UIApplication.sharedApplication.keyWindow.rootViewController;
        AttachVisibleCatalogs(visible, 0);
    });
}
%hook YTIdentityControllerImpl
- (id)activeIdentity {
    YTMUCatalogObserveIdentityProvider(self);
    return %orig;
}
%end
%hook YTPivotBarViewController
- (void)viewDidAppear:(BOOL)animated { YTMUCatalogSetPivot(self); %orig; RefreshCatalogsAfterSelection(); }
- (void)selectItemWithPivotIdentifier:(NSString *)identifier { YTMUCatalogSetPivot(self); %orig; RefreshCatalogsAfterSelection(); }
%end
%hook YTMBrowseViewController
- (void)loadWithRequest:(id)request {
    id body = CatalogValue(request, @"unserializedBody") ?: CatalogValue(request, @"protoRequest") ?: request;
    NSString *identifier = CatalogValue(body, @"browseId");
    if ([identifier isKindOfClass:NSString.class]) objc_setAssociatedObject(self, &CatalogBrowseIDKey, identifier, OBJC_ASSOCIATION_COPY_NONATOMIC);
    %orig;
    dispatch_async(dispatch_get_main_queue(), ^{ AttachCatalog(self); });
}
- (void)viewDidAppear:(BOOL)animated { %orig; AttachCatalog(self); }
- (void)didAddResponseViewController { %orig; AttachCatalog(self); }
%end
%hook YTMBrowseResponseViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *host = self.parentViewController;
    while (host && ![host isKindOfClass:NSClassFromString(@"YTMBrowseViewController")]) host = host.parentViewController;
    if (host) AttachCatalog(host);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    UIViewController *host = self.parentViewController;
    while (host && ![host isKindOfClass:NSClassFromString(@"YTMBrowseViewController")]) host = host.parentViewController;
    if (host) AttachCatalog(host);
}
%end
%hook YTPlayerViewController
- (void)setPlayerResponse:(id)response {
    %orig;
    id data = CatalogValue(response, @"playerData");
    id details = CatalogValue(data, @"videoDetails");
    NSString *identifier = CatalogValue(details, @"videoId");
    NSString *title = CatalogValue(details, @"title");
    if (YTMUYouTubeVideoIDIsValid(identifier) && title.length) {
        NSArray *pictures = CatalogValue(CatalogValue(details, @"thumbnail"), @"thumbnailsArray");
        NSString *art = CatalogValue(pictures.lastObject, @"url") ?: @"";
        NSURL *url = [NSURL URLWithString:art];
        if (![url.scheme isEqual:@"https"] || ![@[@"i.ytimg.com", @"i9.ytimg.com"] containsObject:url.host]) art = @"";
        NSDictionary *track = @{@"id":identifier, @"kind":@"track", @"title":title,
            @"artist":CatalogValue(details, @"author") ?: @"", @"art":art, @"duration":@"", @"musicType":@""};
        dispatch_async(dispatch_get_main_queue(), ^{ [YTMUNativeCatalog.shared rememberTrack:track]; });
    }
}
%end
