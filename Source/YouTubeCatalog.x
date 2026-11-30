#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "RegularYouTube/YTMURegularYouTube.h"
#import "RegularYouTube/YTMUYouTubeCatalogController.h"
#import "RegularYouTube/YTMUYouTubeCatalogRoutes.h"
#import "Headers/YTPivotBarViewController.h"

@interface YTMLightweightMessageCell : UIView
@end

static __weak UIViewController *CatalogPivot;
static id CatalogValue(id object, NSString *key) {
    if (![object respondsToSelector:NSSelectorFromString(key)]) return nil;
    @try { return [object valueForKey:key]; } @catch (__unused NSException *exception) { return nil; }
}

%hook YTPivotBarViewController
- (void)viewDidAppear:(BOOL)animated {
    CatalogPivot = self;
    %orig;
}
- (void)selectItemWithPivotIdentifier:(NSString *)identifier {
    CatalogPivot = self;
    %orig;
    if (YTMURegularYouTubeEnabled() && YTMUYouTubeCatalogURL(identifier))
        YTMUShowYouTubeCatalog(self, identifier, self);
}
- (void)didTapItemWithRenderer:(id)renderer {
    CatalogPivot = self;
    %orig;
    NSString *identifier = CatalogValue(renderer, @"pivotIdentifier") ?:
        CatalogValue(CatalogValue(renderer, @"pivotBarItemRenderer"), @"pivotIdentifier");
    if (YTMURegularYouTubeEnabled() && YTMUYouTubeCatalogURL(identifier))
        YTMUShowYouTubeCatalog(self, identifier, self);
}
%end

// Also cover an already-visible, region-blocked home restored before the tab
// selection hooks fire. Add a real action instead of merely hiding the error.
%hook YTMLightweightMessageCell
- (void)setRenderer:(id)renderer {
    %orig;
    id icon = CatalogValue(renderer, @"icon");
    if (YTMURegularYouTubeEnabled() && [CatalogValue(icon, @"iconType") integerValue] == 187) {
        id message = CatalogValue(self, @"messageView");
        if (!message && class_getInstanceVariable([self class], "_messageView")) message = [self valueForKey:@"_messageView"];
        if ([message respondsToSelector:NSSelectorFromString(@"setButtonTitle:")])
            [message setValue:([NSLocale.preferredLanguages.firstObject hasPrefix:@"ko"] ? @"일반 YouTube 열기" : @"Open regular YouTube") forKey:@"buttonTitle"];
    }
}
- (void)messageViewDidTapButton:(id)message {
    id renderer = CatalogValue(self, @"renderer");
    if (YTMURegularYouTubeEnabled() && CatalogPivot &&
        [CatalogValue(CatalogValue(renderer, @"icon"), @"iconType") integerValue] == 187) {
        NSString *pivot = CatalogValue(CatalogPivot, @"selectedPivotIdentifier");
        YTMUShowYouTubeCatalog(CatalogPivot, YTMUYouTubeCatalogURL(pivot) ? pivot : @"FEmusic_home", CatalogPivot);
        return;
    }
    %orig;
}
%end
