#import <UIKit/UIKit.h>
@interface YTMUYouTubeCatalogController : UIViewController <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
@property (nonatomic, weak) id nativeResponder;
- (instancetype)initWithPage:(NSString *)page;
- (void)refreshIfAccountChanged;
@end
void YTMUCatalogSetPivot(UIViewController *pivot);
void YTMUAttachNativeCatalog(UIViewController *host, NSString *identifier);
void YTMUShowYouTubeCatalog(UIViewController *presenter, NSString *pivot, id nativeResponder);
