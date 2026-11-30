#import "YTMUYouTubeCatalogController.h"
#import "YTMUNativeCatalog.h"
#import "../YouTubeAuth/YTMUYouTubeLoginController.h"
#import "YTMURegularYouTube.h"
#import <objc/message.h>
#import <objc/runtime.h>
static __weak UIViewController *NativePivot;
static const char CatalogChildKey;
static NSString *T(NSString *ko, NSString *en) { return [NSLocale.preferredLanguages.firstObject hasPrefix:@"ko"] ? ko : en; }
static BOOL IsCatalog(NSString *identifier) { return [@[@"FEmusic_home", @"FEmusic_library_landing"] containsObject:identifier]; }
static BOOL NativeMethodMatches(Method method, const char *result, NSArray<NSString *> *arguments) {
    if (!method || method_getNumberOfArguments(method) != arguments.count + 2) return NO;
    char type[32]; method_getReturnType(method, type, sizeof(type)); if (strcmp(type, result)) return NO;
    for (NSUInteger i = 0; i < arguments.count; i++) { method_getArgumentType(method, (unsigned int)i + 2, type, sizeof(type)); if (strcmp(type, arguments[i].UTF8String)) return NO; }
    return YES;
}
@interface YTMUMusicRowCell : UITableViewCell
@property UIImageView *art;
@property UILabel *nameLabel, *artistLabel, *durationLabel;
@property NSString *artURL;
@end
@implementation YTMUMusicRowCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self = [super initWithStyle:style reuseIdentifier:identifier])) {
        self.backgroundColor = UIColor.clearColor;
        _art = [UIImageView new]; _art.contentMode = UIViewContentModeScaleAspectFill; _art.clipsToBounds = YES; _art.layer.cornerRadius = 10; _art.backgroundColor = UIColor.secondarySystemBackgroundColor;
        _nameLabel = [UILabel new]; _nameLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold]; _nameLabel.numberOfLines = 2;
        _artistLabel = [UILabel new]; _artistLabel.font = [UIFont systemFontOfSize:13]; _artistLabel.textColor = UIColor.secondaryLabelColor;
        _durationLabel = [UILabel new]; _durationLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular]; _durationLabel.textColor = UIColor.secondaryLabelColor;
        UIStackView *labels = [[UIStackView alloc] initWithArrangedSubviews:@[_nameLabel, _artistLabel]]; labels.axis = UILayoutConstraintAxisVertical; labels.spacing = 5;
        for (UIView *view in @[_art, labels, _durationLabel]) { view.translatesAutoresizingMaskIntoConstraints = NO; [self.contentView addSubview:view]; }
        [_durationLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [NSLayoutConstraint activateConstraints:@[
            [_art.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:20], [_art.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor], [_art.widthAnchor constraintEqualToConstant:56], [_art.heightAnchor constraintEqualToConstant:56],
            [labels.leadingAnchor constraintEqualToAnchor:_art.trailingAnchor constant:13], [labels.centerYAnchor constraintEqualToAnchor:_art.centerYAnchor], [labels.trailingAnchor constraintLessThanOrEqualToAnchor:_durationLabel.leadingAnchor constant:-12],
            [_durationLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-20], [_durationLabel.centerYAnchor constraintEqualToAnchor:_art.centerYAnchor]]];
        self.accessibilityTraits |= UIAccessibilityTraitButton;
    } return self;
}
@end
@interface YTMUYouTubeCatalogController ()
@property NSString *rootPage, *page, *pageTitle, *account;
@property UITableView *table;
@property UISearchBar *search;
@property UISegmentedControl *filter;
@property UIButton *backButton, *moreButton, *connectButton;
@property UILabel *heading, *subtitle, *stateLabel;
@property NSArray<NSDictionary *> *sections;
@property NSString *continuation;
@property NSMutableSet *seenContinuations;
@property NSUInteger generation, sessionRevision;
@property BOOL loading, loadingMore;
@property UIActivityIndicatorView *spinner;
@end
@implementation YTMUYouTubeCatalogController
- (instancetype)initWithPage:(NSString *)page { if ((self = [super init])) { _rootPage = page; _page = page; _sections = @[]; _seenContinuations = [NSMutableSet set]; } return self; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain]; self.table.backgroundColor = UIColor.systemBackgroundColor;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone; self.table.dataSource = self; self.table.delegate = self; self.table.rowHeight = 78;
    [self.table registerClass:YTMUMusicRowCell.class forCellReuseIdentifier:@"music"]; self.table.translatesAutoresizingMaskIntoConstraints = NO; [self.view addSubview:self.table];
    [NSLayoutConstraint activateConstraints:@[[self.table.topAnchor constraintEqualToAnchor:self.view.topAnchor], [self.table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor], [self.table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor], [self.table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]]];
    self.table.refreshControl = [UIRefreshControl new]; [self.table.refreshControl addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
    self.heading = [UILabel new]; self.heading.font = [UIFont systemFontOfSize:30 weight:UIFontWeightBold];
    self.subtitle = [UILabel new]; self.subtitle.font = [UIFont systemFontOfSize:13]; self.subtitle.textColor = UIColor.secondaryLabelColor;
    self.search = [UISearchBar new]; self.search.placeholder = T(@"음악 검색", @"Search music"); self.search.searchBarStyle = UISearchBarStyleMinimal; self.search.delegate = self; self.search.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.filter = [[UISegmentedControl alloc] initWithItems:@[T(@"좋아요한 음악", @"Liked music"), T(@"재생목록", @"Playlists")]]; self.filter.selectedSegmentIndex = 0; [self.filter addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
    [self.search.heightAnchor constraintEqualToConstant:48].active = YES;
    NSLayoutConstraint *filterHeight = [self.filter.heightAnchor constraintEqualToConstant:36];
    filterHeight.priority = UILayoutPriorityRequired - 1; filterHeight.active = YES;
    self.backButton = [UIButton buttonWithType:UIButtonTypeSystem]; [self.backButton setTitle:T(@"‹ 돌아가기", @"‹ Back") forState:UIControlStateNormal]; self.backButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft; [self.backButton addTarget:self action:@selector(back) forControlEvents:UIControlEventTouchUpInside];
    self.stateLabel = [UILabel new]; self.stateLabel.numberOfLines = 0; self.stateLabel.font = [UIFont systemFontOfSize:14]; self.stateLabel.textColor = UIColor.secondaryLabelColor;
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium]; self.spinner.hidesWhenStopped = YES;
    self.connectButton = [UIButton buttonWithType:UIButtonTypeSystem]; [self.connectButton addTarget:self action:@selector(connectYouTube) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:@[self.backButton, self.heading, self.subtitle, self.connectButton, self.search, self.filter, self.spinner, self.stateLabel]];
    header.axis = UILayoutConstraintAxisVertical; header.spacing = 10; header.layoutMarginsRelativeArrangement = YES; header.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(18,20,12,20); self.table.tableHeaderView = header;
    self.moreButton = [UIButton buttonWithType:UIButtonTypeSystem]; [self.moreButton setTitle:T(@"더 불러오기", @"Load more") forState:UIControlStateNormal]; self.moreButton.frame = CGRectMake(0,0,300,56); [self.moreButton addTarget:self action:@selector(more) forControlEvents:UIControlEventTouchUpInside];
    [self reload];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self refreshIfAccountChanged]; }
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews]; UIView *header = self.table.tableHeaderView;
    CGFloat height = [header systemLayoutSizeFittingSize:CGSizeMake(self.table.bounds.size.width, UILayoutFittingCompressedSize.height) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height;
    if (fabs(header.frame.size.width - self.table.bounds.size.width) > 1 || fabs(header.frame.size.height - height) > 1) { header.frame = CGRectMake(0,0,self.table.bounds.size.width,height); self.table.tableHeaderView = header; }
}
- (void)refreshIfAccountChanged {
    if (!self.isViewLoaded) return;
    if (![self.account isEqual:YTMUNativeCatalog.shared.accountKey] || self.sessionRevision != YTMUNativeCatalog.shared.sessionRevision) [self reload];
    else if ([self.page isEqual:@"home"] && !self.loading && !self.search.text.length) {
        NSArray *recent = YTMUNativeCatalog.shared.recentTracks;
        NSArray *shown;
        for (NSDictionary *section in self.sections) if ([section[@"key"] isEqual:@"recent"]) shown = section[@"rows"];
        if (![shown isEqual:recent]) [self replaceSection:@"recent" title:T(@"최근 재생", @"Recently played") rows:recent];
    }
}
- (void)connectYouTube {
    [self.search resignFirstResponder];
    YTMUYouTubeLoginController *login = [YTMUYouTubeLoginController new];
    __weak typeof(self) weakSelf = self; login.connected = ^{ [weakSelf reload]; };
    [self presentViewController:[[UINavigationController alloc] initWithRootViewController:login] animated:YES completion:nil];
}
- (void)render {
    [self.connectButton setTitle:YTMUNativeCatalog.shared.isSignedIn ? T(@"YouTube 계정 다시 연결", @"Reconnect YouTube") : T(@"YouTube 계정 연결", @"Connect YouTube") forState:UIControlStateNormal];
    self.backButton.hidden = ![self.page hasPrefix:@"playlist:"]; self.filter.hidden = ![self.page isEqual:@"library"] || self.search.text.length;
    self.heading.text = self.pageTitle ?: ([self.page isEqual:@"home"] ? T(@"홈", @"Home") : T(@"보관함", @"Library"));
    self.subtitle.text = YTMUNativeCatalog.shared.accountName.length ? YTMUNativeCatalog.shared.accountName : T(@"내 음악을 한곳에서", @"Your music, in one place");
    self.stateLabel.hidden = !self.stateLabel.text.length;
    if (self.loading) [self.spinner startAnimating]; else { [self.spinner stopAnimating]; [self.table.refreshControl endRefreshing]; }
    self.moreButton.enabled = !self.loadingMore; self.table.tableFooterView = self.continuation.length ? self.moreButton : [UIView new]; [self.table reloadData]; [self.view setNeedsLayout];
}
- (void)replaceSection:(NSString *)key title:(NSString *)title rows:(NSArray *)rows {
    NSMutableArray *sections = self.sections.mutableCopy; NSUInteger index = [sections indexOfObjectPassingTest:^BOOL(NSDictionary *s, NSUInteger i, BOOL *stop) { return [s[@"key"] isEqual:key]; }];
    NSDictionary *section = @{@"key":key, @"title":title, @"rows":rows ?: @[]};
    if (index != NSNotFound) sections[index] = section; else if ([key isEqual:@"recent"]) [sections insertObject:section atIndex:0]; else [sections addObject:section];
    if ([self.page isEqual:@"home"] && !self.search.text.length) {
        NSArray *order = @[@"recent", @"likes", @"playlists", @"discover"];
        [sections sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            NSUInteger x = [order indexOfObject:a[@"key"]], y = [order indexOfObject:b[@"key"]];
            return x == y ? NSOrderedSame : x < y ? NSOrderedAscending : NSOrderedDescending;
        }];
    }
    self.sections = sections; [self render];
}
- (BOOL)accepts:(NSUInteger)generation { return self.generation == generation && [self.account isEqual:YTMUNativeCatalog.shared.accountKey] && self.sessionRevision == YTMUNativeCatalog.shared.sessionRevision; }
- (void)reload {
    NSUInteger generation = ++self.generation; self.account = YTMUNativeCatalog.shared.accountKey; self.sessionRevision = YTMUNativeCatalog.shared.sessionRevision; self.sections = @[]; self.continuation = nil; self.loading = YES; self.loadingMore = NO; self.stateLabel.text = @""; [self.seenContinuations removeAllObjects]; [self render];
    if (self.search.text.length) {
        [YTMUNativeCatalog.shared search:self.search.text completion:^(NSDictionary *page, NSError *error) { if (![self accepts:generation]) return; self.loading = NO; self.stateLabel.text = error.localizedDescription ?: ([page[@"tracks"] count] ? @"" : T(@"검색 결과가 없습니다.", @"No music found.")); [self replaceSection:@"search" title:T(@"검색 결과", @"Search results") rows:page[@"tracks"]]; }]; return;
    }
    if ([self.page isEqual:@"home"]) {
        [self replaceSection:@"recent" title:T(@"최근 재생", @"Recently played") rows:YTMUNativeCatalog.shared.recentTracks];
        if (!YTMUNativeCatalog.shared.isSignedIn) {
            self.stateLabel.text = T(@"YouTube 계정을 연결하면 좋아요한 음악과 재생목록을 볼 수 있어요.", @"Connect YouTube to see your liked music and playlists.");
            [YTMUNativeCatalog.shared search:T(@"공식 음원 official audio", @"official audio music") completion:^(NSDictionary *page, NSError *error) { if (![self accepts:generation]) return; self.loading = NO; if (error && !YTMUNativeCatalog.shared.recentTracks.count) self.stateLabel.text = error.localizedDescription; [self replaceSection:@"discover" title:T(@"음악 둘러보기", @"Discover music") rows:page[@"tracks"]]; }]; return;
        }
        __block NSUInteger remaining = 2; void (^done)(void) = ^{ if ([self accepts:generation] && --remaining == 0) { self.loading = NO; [self render]; } };
        [YTMUNativeCatalog.shared likedMusic:nil completion:^(NSDictionary *page, NSError *error) { if (![self accepts:generation]) return; NSArray *rows = page[@"tracks"] ?: @[]; [self replaceSection:@"likes" title:T(@"좋아요한 음악", @"Liked music") rows:[rows subarrayWithRange:NSMakeRange(0,MIN(8,rows.count))]]; if (error || [page[@"warning"] length]) self.stateLabel.text = error.localizedDescription ?: page[@"warning"]; done(); }];
        [YTMUNativeCatalog.shared browse:@"FEplaylist_aggregation" continuation:nil completion:^(NSDictionary *page, NSError *error) { if (![self accepts:generation]) return; [self replaceSection:@"playlists" title:T(@"내 재생목록", @"My playlists") rows:page[@"playlists"]]; if (error || [page[@"warning"] length]) self.stateLabel.text = error.localizedDescription ?: page[@"warning"]; done(); }]; return;
    }
    YTMUCatalogCompletion completion = ^(NSDictionary *page, NSError *error) {
        if (![self accepts:generation]) return; self.loading = NO; self.continuation = page[@"continuation"]; BOOL playlists = [self.page isEqual:@"library"] && self.filter.selectedSegmentIndex == 1;
        NSArray *rows = page[playlists ? @"playlists" : @"tracks"] ?: @[]; self.stateLabel.text = error.localizedDescription ?: ([page[@"warning"] length] ? page[@"warning"] : nil) ?: (rows.count ? @"" : T(@"아직 표시할 음악이 없어요. 다음 목록이 있으면 아래에서 불러올 수 있습니다.", @"No music on this page yet. Load the next page below if available.")); [self replaceSection:@"list" title:@"" rows:rows];
    };
    if ([self.page hasPrefix:@"playlist:"]) [YTMUNativeCatalog.shared browse:[@"VL" stringByAppendingString:[self.page substringFromIndex:9]] continuation:nil completion:completion];
    else if (self.filter.selectedSegmentIndex == 1) [YTMUNativeCatalog.shared browse:@"FEplaylist_aggregation" continuation:nil completion:completion];
    else [YTMUNativeCatalog.shared likedMusic:nil completion:completion];
}
- (void)more {
    if (!self.continuation.length || self.loadingMore || [self.seenContinuations containsObject:self.continuation]) return;
    NSString *token = self.continuation; [self.seenContinuations addObject:token]; self.loadingMore = YES; [self render]; NSUInteger generation = self.generation;
    YTMUCatalogCompletion completion = ^(NSDictionary *page, NSError *error) {
        if (![self accepts:generation]) return; self.loadingMore = NO;
        if (error) { [self.seenContinuations removeObject:token]; self.stateLabel.text = error.localizedDescription; [self render]; return; }
        self.continuation = page[@"continuation"]; BOOL playlists = [self.page isEqual:@"library"] && self.filter.selectedSegmentIndex == 1;
        NSMutableArray *rows = [self.sections.firstObject[@"rows"] mutableCopy] ?: [NSMutableArray array]; NSMutableSet *ids = [NSMutableSet set]; for (NSDictionary *row in rows) [ids addObject:row[@"id"]];
        for (NSDictionary *row in page[playlists ? @"playlists" : @"tracks"]) if (![ids containsObject:row[@"id"]]) { [rows addObject:row]; [ids addObject:row[@"id"]]; }
        self.stateLabel.text = rows.count ? @"" : T(@"이 목록에서 음악을 찾지 못했습니다.", @"No music found on this page."); [self replaceSection:@"list" title:@"" rows:rows];
    };
    if ([self.page hasPrefix:@"playlist:"]) [YTMUNativeCatalog.shared browse:[@"VL" stringByAppendingString:[self.page substringFromIndex:9]] continuation:token completion:completion];
    else if (self.filter.selectedSegmentIndex == 1) [YTMUNativeCatalog.shared browse:@"FEplaylist_aggregation" continuation:token completion:completion];
    else [YTMUNativeCatalog.shared likedMusic:token completion:completion];
}
- (void)back { self.page = self.rootPage; self.pageTitle = nil; self.search.text = @""; [self reload]; }
- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)text { self.generation++; [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(reload) object:nil]; [self performSelector:@selector(reload) withObject:nil afterDelay:text.length ? 0.4 : 0]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar { [searchBar resignFirstResponder]; [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(reload) object:nil]; [self reload]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return [self.sections[section][@"rows"] count]; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return self.sections[section][@"title"]; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    YTMUMusicRowCell *cell = [tableView dequeueReusableCellWithIdentifier:@"music" forIndexPath:path]; NSDictionary *row = self.sections[path.section][@"rows"][path.row]; cell.nameLabel.text = row[@"title"]; cell.artistLabel.text = row[@"artist"]; cell.durationLabel.text = [row[@"kind"] isEqual:@"playlist"] ? @"›" : row[@"duration"];
    cell.art.image = [UIImage systemImageNamed:[row[@"kind"] isEqual:@"playlist"] ? @"music.note.list" : @"music.note"]; cell.artURL = row[@"art"];
    static NSCache *cache; static dispatch_once_t once; dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 120; }); UIImage *cached = [cache objectForKey:cell.artURL];
    if (cached) cell.art.image = cached; else if (cell.artURL.length) { NSString *url = cell.artURL;
        [[NSURLSession.sharedSession dataTaskWithURL:[NSURL URLWithString:url] completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) { UIImage *image = data.length < 3 * 1024 * 1024 ? [UIImage imageWithData:data] : nil; if (image) { [cache setObject:image forKey:url]; dispatch_async(dispatch_get_main_queue(), ^{ if ([cell.artURL isEqual:url]) cell.art.image = image; }); } }] resume]; }
    cell.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", row[@"title"], row[@"artist"]]; return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES]; NSDictionary *row = self.sections[path.section][@"rows"][path.row];
    if ([row[@"kind"] isEqual:@"playlist"]) { self.page = [@"playlist:" stringByAppendingString:row[@"id"]]; self.pageTitle = row[@"title"]; self.search.text = @""; [self reload]; return; }
    id endpoint = [NSClassFromString(@"YTIWatchEndpoint") new], command = [NSClassFromString(@"YTICommand") new]; Class eventClass = NSClassFromString(@"YTAccountScopedCommandResponderEvent");
    SEL factory = NSSelectorFromString(@"eventForActiveIdentityInGlobalScopeWithCommand:fromView:displayTitle:firstResponder:"), send = NSSelectorFromString(@"sendWithStrictHandling:"); BOOL handled = NO;
    @try { if (YTMUYouTubeVideoIDIsValid(row[@"id"]) && [endpoint respondsToSelector:NSSelectorFromString(@"setVideoId:")] && [command respondsToSelector:NSSelectorFromString(@"setWatchEndpoint:")] && NativeMethodMatches(class_getClassMethod(eventClass, factory), "@", @[@"@", @"@", @"@", @"@"]) && self.nativeResponder) {
        [endpoint setValue:row[@"id"] forKey:@"videoId"]; [command setValue:endpoint forKey:@"watchEndpoint"];
        id event = ((id (*)(id, SEL, id, id, id, id))objc_msgSend)(eventClass, factory, command, self.view, row[@"title"], self.nativeResponder); if (NativeMethodMatches(class_getInstanceMethod([event class], send), "B", @[@"B"])) handled = ((BOOL (*)(id, SEL, BOOL))objc_msgSend)(event, send, NO);
    } } @catch (__unused NSException *exception) { handled = NO; }
    if (handled) [YTMUNativeCatalog.shared rememberTrack:row]; else { self.stateLabel.text = T(@"이 앱 버전의 플레이어 연결을 지원하지 않습니다.", @"The player connection is unsupported in this app version."); [self render]; }
}
@end
void YTMUCatalogSetPivot(UIViewController *pivot) { NativePivot = pivot; }
static UIViewController *FindResponse(UIViewController *parent) {
    if ([NSStringFromClass(parent.class) isEqual:@"YTMBrowseResponseViewController"]) return parent;
    for (UIViewController *child in parent.childViewControllers) { UIViewController *found = FindResponse(child); if (found) return found; } return nil;
}
void YTMUAttachNativeCatalog(UIViewController *host, NSString *identifier) {
    if (!host.isViewLoaded) return; UIViewController *response = FindResponse(host); if (!response || !response.isViewLoaded) return;
    YTMUYouTubeCatalogController *child = objc_getAssociatedObject(response, &CatalogChildKey);
    BOOL enabled = IsCatalog(identifier) && YTMURegularYouTubeEnabled();
    NSString *page = [identifier isEqual:@"FEmusic_home"] ? @"home" : @"library";
    if (child && (!enabled || ![child.rootPage isEqual:page])) {
        [child willMoveToParentViewController:nil]; [child.view removeFromSuperview]; [child removeFromParentViewController];
        objc_setAssociatedObject(response, &CatalogChildKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); child = nil;
    }
    if (!enabled) return;
    if (child && child.parentViewController == response && child.view.superview == response.view) { [child refreshIfAccountChanged]; [response.view bringSubviewToFront:child.view]; return; }
    if (!child) child = [[YTMUYouTubeCatalogController alloc] initWithPage:page];
    child.nativeResponder = host;
    BOOL addParent = child.parentViewController != response;
    if (addParent) { [child willMoveToParentViewController:nil]; [child removeFromParentViewController]; [response addChildViewController:child]; }
    child.view.translatesAutoresizingMaskIntoConstraints = NO; [response.view addSubview:child.view];
    [NSLayoutConstraint activateConstraints:@[[child.view.topAnchor constraintEqualToAnchor:response.view.safeAreaLayoutGuide.topAnchor], [child.view.bottomAnchor constraintEqualToAnchor:response.view.safeAreaLayoutGuide.bottomAnchor], [child.view.leadingAnchor constraintEqualToAnchor:response.view.leadingAnchor], [child.view.trailingAnchor constraintEqualToAnchor:response.view.trailingAnchor]]];
    if (addParent) [child didMoveToParentViewController:response]; objc_setAssociatedObject(response, &CatalogChildKey, child, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
void YTMUShowYouTubeCatalog(UIViewController *presenter, NSString *pivot, id nativeResponder) {
    if (!IsCatalog(pivot)) return; void (^select)(void) = ^{ SEL selector = NSSelectorFromString(@"selectItemWithPivotIdentifier:"); if ([NativePivot respondsToSelector:selector]) ((void (*)(id, SEL, id))objc_msgSend)(NativePivot, selector, pivot); };
    if (presenter.presentingViewController || presenter.navigationController.presentingViewController) [presenter dismissViewControllerAnimated:YES completion:select]; else select();
}
