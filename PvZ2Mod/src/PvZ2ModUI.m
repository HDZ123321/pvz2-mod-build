//
// PvZ2ModUI.m
// 植物大战僵尸2 国服 v4.3.3 防卡死独立穿透悬浮球与六分页控制面板（含多存档切换/一键新开局）v3.2
//
// v3.2 防卡死 UI 架构升级：
//   1. windowLevel 降至 UIWindowLevelNormal + 10.0：绝不覆盖隐私弹窗、实名认证、系统 Alert、键盘与广告窗口
//   2. PvZ2PassthroughRootVC 严格锁定横屏（UIInterfaceOrientationMaskLandscape），彻底根治竖屏/横屏坐标系错位无响应
//   3. 重写 canBecomeKeyWindow 门控：仅主动点击输入框打字时临时放开 keyWindow，编辑结束与面板收起双处立即归还给游戏主窗
//   4. 启动期 constructor 第一时间执行 pending_switch.plist 落地（抢在游戏读 pp.dat 前），悬浮球延后至 gLawnApp 就绪后单次挂载
//   5. 面板内嵌二次确认卡片，全程零 UIAlertController / 零额外 UIWindow 弹窗干扰
//

#import "PvZ2ModEngine.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

#pragma mark - 防卡死独立穿透窗口（V33 独立类名，彻底避免底包旧版 dylib 同名类冲突）

@interface PvZ2PassthroughWindowV34 : UIWindow
@property (nonatomic, assign) BOOL allowKeyWindow;
@end

@implementation PvZ2PassthroughWindowV34

- (BOOL)canBecomeKeyWindow {
    return self.allowKeyWindow;
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (!hit || hit == self || hit == self.rootViewController.view) {
        return nil;
    }
    return hit;
}

@end

@interface PvZ2PassthroughRootVCV34 : UIViewController
@property (nonatomic, copy) void (^onLayoutChange)(void);
@end

@implementation PvZ2PassthroughRootVCV34

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.onLayoutChange) {
        self.onLayoutChange();
    }
}

- (BOOL)shouldAutorotate {
    return YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    // 严格跟随 PvZ2 横屏模式，防止高优先级窗口返回 MaskAll 导致 iOS 坐标系与触摸点错位卡死
    return UIInterfaceOrientationMaskLandscape;
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    return YES;
}

@end

static UIWindowScene *pvz2_active_window_scene(void) {
    if (@available(iOS 13.0, *)) {
        UIApplication *app = [UIApplication sharedApplication];
        for (UIScene *scene in app.connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive &&
                [scene isKindOfClass:[UIWindowScene class]]) {
                return (UIWindowScene *)scene;
            }
        }
        for (UIScene *scene in app.connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                return (UIWindowScene *)scene;
            }
        }
    }
    return nil;
}

static UIWindow *pvz2_game_main_window(UIWindow *excludeWindow) {
    UIApplication *app = [UIApplication sharedApplication];
    if (@available(iOS 13.0, *)) {
        UIWindowScene *ws = pvz2_active_window_scene();
        if (ws) {
            for (UIWindow *w in ws.windows) {
                if (w != excludeWindow && !w.hidden && w.windowLevel == UIWindowLevelNormal) return w;
            }
            for (UIWindow *w in ws.windows) {
                if (w != excludeWindow && w.isKeyWindow && !w.hidden) return w;
            }
        }
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    for (UIWindow *w in app.windows) {
        if (w != excludeWindow && !w.hidden && w.windowLevel == UIWindowLevelNormal) return w;
    }
    if (app.keyWindow && app.keyWindow != excludeWindow && !app.keyWindow.hidden) return app.keyWindow;
#pragma clang diagnostic pop
    return nil;
}

#pragma mark - 悬浮球与六分页面板控制器

@interface PvZ2ModOverlayV34 : NSObject <UITextFieldDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, strong) PvZ2PassthroughWindowV34 *hudWindow;
@property (nonatomic, weak)   UIWindow *savedGameWindow;
@property (nonatomic, strong) UIButton *floatButton;
@property (nonatomic, strong) UIView *overlayView;
@property (nonatomic, strong) UIView *confirmModalView;
@property (nonatomic, copy)   void (^pendingConfirmBlock)(void);
@property (nonatomic, strong) UISegmentedControl *tabControl;
@property (nonatomic, strong) UIStackView *contentStack;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, assign) NSInteger selectedTab;
@property (nonatomic, assign) BOOL installed;
@property (nonatomic, assign) NSInteger installRetryCount;

// 槽位列表映射表（用于点击按钮按索引取 slotId）
@property (nonatomic, strong) NSArray<NSDictionary<NSString *, id> *> *cachedSlots;

// 分页0: 局内战斗
@property (nonatomic, strong) UITextField *tfSun;
@property (nonatomic, strong) UISegmentedControl *speedControl;
// 分页2: 植物养成
@property (nonatomic, strong) UITextField *tfPlantName;
@property (nonatomic, strong) UITextField *tfPieceCount;
// 分页3: 战令/特权
@property (nonatomic, strong) UITextField *tfBOLevel;
@property (nonatomic, strong) UITextField *tfPVPLevel;
// 分页4: 资源/发奖
@property (nonatomic, strong) UITextField *tfCoins;
@property (nonatomic, strong) UITextField *tfGems;
@property (nonatomic, strong) UITextField *tfRechargeGems;
@property (nonatomic, strong) UITextField *tfRewardType;
@property (nonatomic, strong) UITextField *tfRewardItem;
@property (nonatomic, strong) UITextField *tfRewardCount;
// 分页5: 多存档/新开局
@property (nonatomic, strong) UITextField *tfNewSlotName;
@end

@implementation PvZ2ModOverlayV34

+ (instancetype)shared {
    static PvZ2ModOverlayV34 *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[PvZ2ModOverlayV34 alloc] init];
    });
    return inst;
}

/// 自动接管并静默清除底包中可能残留的任何旧版 PvZ2Mod.dylib 悬浮球、旧窗口与卡死定时器
- (void)purgeLegacyOverlays {
    @try {
        SEL selShared  = NSSelectorFromString(@"shared");
        SEL selDismiss = NSSelectorFromString(@"dismissPanel");
        SEL selTimer   = NSSelectorFromString(@"keepFrontTimer");
        SEL selFloat   = NSSelectorFromString(@"floatButton");
        SEL selOverlay = NSSelectorFromString(@"overlayView");
        SEL selPanel   = NSSelectorFromString(@"panelView");
        SEL selHudWin  = NSSelectorFromString(@"hudWindow");

        for (NSString *clsName in @[@"PvZ2ModOverlay", @"PvZ2ModOverlayV31", @"PvZ2ModOverlayV32", @"PvZ2ModOverlayV33"]) {
            Class cls = NSClassFromString(clsName);
            if (!cls || cls == [PvZ2ModOverlayV34 class]) continue;
            if (![cls respondsToSelector:selShared]) continue;

            id legacy = ((id (*)(id, SEL))objc_msgSend)(cls, selShared);
            if (!legacy) continue;

            if ([legacy respondsToSelector:selDismiss]) {
                ((void (*)(id, SEL))objc_msgSend)(legacy, selDismiss);
            }
            if ([legacy respondsToSelector:selTimer]) {
                id tm = ((id (*)(id, SEL))objc_msgSend)(legacy, selTimer);
                if ([tm isKindOfClass:[NSTimer class]]) {
                    [(NSTimer *)tm invalidate];
                }
            }
            SEL viewSels[] = { selFloat, selOverlay, selPanel };
            for (size_t i = 0; i < sizeof(viewSels) / sizeof(viewSels[0]); i++) {
                SEL s = viewSels[i];
                if ([legacy respondsToSelector:s]) {
                    id v = ((id (*)(id, SEL))objc_msgSend)(legacy, s);
                    if ([v isKindOfClass:[UIView class]]) {
                        UIView *uv = (UIView *)v;
                        uv.hidden = YES;
                        uv.userInteractionEnabled = NO;
                        [uv removeFromSuperview];
                    }
                }
            }
            if ([legacy respondsToSelector:selHudWin]) {
                id hw = ((id (*)(id, SEL))objc_msgSend)(legacy, selHudWin);
                if ([hw isKindOfClass:[UIWindow class]]) {
                    UIWindow *uw = (UIWindow *)hw;
                    uw.hidden = YES;
                    uw.userInteractionEnabled = NO;
                    if (@available(iOS 13.0, *)) {
                        uw.windowScene = nil;
                    }
                }
            }
        }

        // 同时清扫所有非 V33 窗口中残留的旧版穿透窗或旧版塞入主窗口的 "PvZ2" 悬浮按钮
        NSMutableArray<UIWindow *> *allWins = [NSMutableArray array];
        if (@available(iOS 13.0, *)) {
            for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
                if ([sc isKindOfClass:[UIWindowScene class]]) {
                    [allWins addObjectsFromArray:((UIWindowScene *)sc).windows];
                }
            }
        }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (![allWins containsObject:w]) [allWins addObject:w];
        }
#pragma clang diagnostic pop

        for (UIWindow *w in allWins) {
            if (w == self.hudWindow) continue;
            NSString *wCls = NSStringFromClass([w class]);
            if ([wCls isEqualToString:@"PvZ2PassthroughWindow"] || [wCls isEqualToString:@"PvZ2PassthroughWindowV33"]) {
                w.hidden = YES;
                w.userInteractionEnabled = NO;
                continue;
            }
            for (UIView *sub in [w.subviews copy]) {
                if (sub != self.floatButton && [sub isKindOfClass:[UIButton class]]) {
                    NSString *t = [(UIButton *)sub currentTitle] ?: @"";
                    if ([t hasPrefix:@"PvZ2"]) {
                        sub.hidden = YES;
                        [sub removeFromSuperview];
                    }
                }
            }
        }
    } @catch (NSException *ex) {
        (void)ex;
    }
}

- (void)restoreGameKeyWindow {
    if (self.hudWindow) {
        self.hudWindow.allowKeyWindow = NO;
    }
    UIWindow *target = self.savedGameWindow ?: pvz2_game_main_window(self.hudWindow);
    if (target && !target.isKeyWindow) {
        [target makeKeyWindow];
    }
}

- (void)installWhenReady {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self purgeLegacyOverlays];

        // 已挂载后切前台绝不再反复改 hudWindow.hidden / windowScene，避免打断游戏或广告页面
        if (self.installed) {
            if (self.hudWindow && self.floatButton) {
                [self clampFloatButtonInView:self.hudWindow.rootViewController.view snapToEdge:NO];
            }
            return;
        }

        UIWindow *gameWin = pvz2_game_main_window(self.hudWindow);
        BOOL appReady = pvz2_engine_is_app_ready();
        // 等待游戏主窗口就绪且引擎主对象初始化完成（最多等待 ~12 秒兜底）
        if (!gameWin || gameWin.bounds.size.width < 120 || gameWin.bounds.size.height < 120 ||
            (!appReady && self.installRetryCount < 8)) {
            self.installRetryCount++;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                [self installWhenReady];
            });
            return;
        }

        pvz2_engine_init();

        if (!self.hudWindow) {
            PvZ2PassthroughWindowV34 *win = nil;
            if (@available(iOS 13.0, *)) {
                UIWindowScene *ws = pvz2_active_window_scene();
                if (ws) {
                    win = [[PvZ2PassthroughWindowV34 alloc] initWithWindowScene:ws];
                }
            }
            if (!win) {
                win = [[PvZ2PassthroughWindowV34 alloc] initWithFrame:[UIScreen mainScreen].bounds];
            }
            win.backgroundColor = [UIColor clearColor];
            // 仅略高于 Normal 游戏主窗口，绝不压在 StatusBar / Alert / 键盘 / 实名 / 广告弹窗之上
            win.windowLevel = UIWindowLevelNormal + 10.0;
            win.opaque = NO;
            win.allowKeyWindow = NO;

            PvZ2PassthroughRootVCV34 *vc = [[PvZ2PassthroughRootVCV34 alloc] init];
            __weak typeof(self) weakSelf = self;
            vc.onLayoutChange = ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (strongSelf && strongSelf.hudWindow && strongSelf.floatButton) {
                    [strongSelf clampFloatButtonInView:strongSelf.hudWindow.rootViewController.view snapToEdge:NO];
                }
            };
            win.rootViewController = vc;
            win.hidden = NO;
            self.hudWindow = win;
        }

        UIView *hostView = self.hudWindow.rootViewController.view;
        if (!self.floatButton) {
            BOOL isPad = ([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad);
            CGFloat sz = isPad ? 56.0 : 50.0;
            CGFloat startX = MAX(12.0, hostView.bounds.size.width - sz - 10.0);
            CGFloat startY = MAX(60.0, hostView.bounds.size.height * 0.35);

            UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
            btn.frame = CGRectMake(startX, startY, sz, sz);
            btn.layer.cornerRadius = sz * 0.5;
            btn.layer.borderWidth = 2.0;
            btn.layer.borderColor = [UIColor colorWithRed:0.35 green:0.90 blue:0.42 alpha:0.95].CGColor;
            btn.backgroundColor = [UIColor colorWithRed:0.08 green:0.14 blue:0.10 alpha:0.88];
            btn.layer.shadowColor = [UIColor blackColor].CGColor;
            btn.layer.shadowOpacity = 0.45;
            btn.layer.shadowOffset = CGSizeMake(0, 3);
            btn.layer.shadowRadius = 7;
            btn.alpha = 0.82;
            btn.titleLabel.numberOfLines = 2;
            btn.titleLabel.textAlignment = NSTextAlignmentCenter;
            [btn setTitle:@"PvZ2\nv3.4" forState:UIControlStateNormal];
            [btn setTitleColor:[UIColor colorWithRed:1.0 green:0.88 blue:0.30 alpha:1.0] forState:UIControlStateNormal];
            btn.titleLabel.font = [UIFont boldSystemFontOfSize:isPad ? 12.0 : 11.0];
            [btn addTarget:self action:@selector(onTapFloatButton) forControlEvents:UIControlEventTouchUpInside];

            UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPanFloatButton:)];
            [btn addGestureRecognizer:pan];

            self.floatButton = btn;
            [hostView addSubview:btn];
        }

        [self clampFloatButtonInView:hostView snapToEdge:NO];
        self.installed = YES;

        // 挂载后延迟再清扫两次，防止旧版 dylib 定时器稍晚挂载出来的按钮残留在屏幕上
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self purgeLegacyOverlays];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self purgeLegacyOverlays];
        });
    });
}

- (void)clampFloatButtonInView:(UIView *)superview snapToEdge:(BOOL)snap {
    if (!superview || !self.floatButton) return;
    CGFloat w = superview.bounds.size.width;
    CGFloat h = superview.bounds.size.height;
    if (w < 100 || h < 100) return;

    CGFloat halfW = self.floatButton.bounds.size.width * 0.5;
    CGFloat halfH = self.floatButton.bounds.size.height * 0.5;
    CGFloat marginX = 8.0;
    CGFloat minY = halfH + 18.0;
    CGFloat maxY = h - halfH - 16.0;

    CGPoint center = self.floatButton.center;
    center.y = MAX(minY, MIN(maxY, center.y));
    if (snap) {
        BOOL snapLeft = (center.x < w * 0.5);
        center.x = snapLeft ? (halfW + marginX) : (w - halfW - marginX);
        [UIView animateWithDuration:0.22
                              delay:0
                            options:UIViewAnimationOptionCurveEaseOut
                         animations:^{
            self.floatButton.center = center;
            self.floatButton.alpha = 0.72;
        } completion:nil];
    } else {
        center.x = MAX(halfW + marginX, MIN(w - halfW - marginX, center.x));
        self.floatButton.center = center;
    }
}

- (void)onPanFloatButton:(UIPanGestureRecognizer *)pan {
    UIView *superview = self.floatButton.superview;
    if (!superview) return;
    if (pan.state == UIGestureRecognizerStateBegan) {
        self.floatButton.alpha = 1.0;
    }
    CGPoint delta = [pan translationInView:superview];
    CGPoint center = CGPointMake(self.floatButton.center.x + delta.x, self.floatButton.center.y + delta.y);
    CGFloat halfW = self.floatButton.bounds.size.width * 0.5;
    CGFloat halfH = self.floatButton.bounds.size.height * 0.5;
    center.x = MAX(halfW + 6, MIN(superview.bounds.size.width - halfW - 6, center.x));
    center.y = MAX(halfH + 16, MIN(superview.bounds.size.height - halfH - 12, center.y));
    self.floatButton.center = center;
    [pan setTranslation:CGPointZero inView:superview];

    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        [self clampFloatButtonInView:superview snapToEdge:YES];
    }
}

- (void)onTapFloatButton {
    if (self.overlayView) {
        [self dismissPanel];
    } else {
        [self showPanel];
    }
}

#pragma mark - 面板构建与内嵌确认弹窗

- (void)showPanel {
    if (!self.hudWindow) return;
    [self purgeLegacyOverlays];
    UIView *hostView = self.hudWindow.rootViewController.view;
    if (!hostView) return;

    self.savedGameWindow = pvz2_game_main_window(self.hudWindow);

    UIView *overlay = [[UIView alloc] initWithFrame:hostView.bounds];
    overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    overlay.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.56];

    UITapGestureRecognizer *bgTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTapBackground:)];
    bgTap.cancelsTouchesInView = NO;
    bgTap.delegate = self;
    [overlay addGestureRecognizer:bgTap];

    BOOL isPad = ([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad);
    CGFloat cardW = MIN(isPad ? 520.0 : 464.0, hostView.bounds.size.width - 20.0);
    CGFloat cardH = MIN(hostView.bounds.size.height - 20.0, isPad ? 580.0 : 364.0);

    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor colorWithRed:0.08 green:0.12 blue:0.10 alpha:0.96];
    card.layer.cornerRadius = 14;
    card.layer.borderWidth = 1.3;
    card.layer.borderColor = [UIColor colorWithRed:0.35 green:0.86 blue:0.42 alpha:0.65].CGColor;
    card.tag = 9527;
    [overlay addSubview:card];

    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:overlay.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:overlay.centerYAnchor],
        [card.widthAnchor constraintEqualToConstant:cardW],
        [card.heightAnchor constraintEqualToConstant:cardH],
    ]];

    UIView *header = [[UIView alloc] init];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:header];

    UILabel *title = [[UILabel alloc] init];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"PvZ2 4.3.3 全能多档版 v3.4";
    title.font = [UIFont boldSystemFontOfSize:14.0];
    title.textColor = [UIColor colorWithRed:1.0 green:0.88 blue:0.30 alpha:1.0];
    [header addSubview:title];

    UIButton *quickSaveBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    quickSaveBtn.translatesAutoresizingMaskIntoConstraints = NO;
    quickSaveBtn.tag = 416;
    [quickSaveBtn setTitle:@"新开局 / 换存档" forState:UIControlStateNormal];
    [quickSaveBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    quickSaveBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    quickSaveBtn.backgroundColor = [UIColor colorWithRed:0.90 green:0.52 blue:0.12 alpha:1.0];
    quickSaveBtn.layer.cornerRadius = 6;
    [quickSaveBtn addTarget:self action:@selector(onTapAction:) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:quickSaveBtn];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [closeBtn setTitle:@"收起" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor colorWithWhite:0.86 alpha:1.0] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    [closeBtn addTarget:self action:@selector(dismissPanel) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:closeBtn];

    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"战斗", @"强化", @"植物", @"战令", @"资源", @"新局/档"]];
    seg.translatesAutoresizingMaskIntoConstraints = NO;
    if (self.selectedTab < 0 || self.selectedTab > 5) self.selectedTab = 0;
    seg.selectedSegmentIndex = self.selectedTab;
    seg.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    if (@available(iOS 13.0, *)) {
        seg.selectedSegmentTintColor = [UIColor colorWithRed:0.20 green:0.66 blue:0.32 alpha:1.0];
    }
    [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:0.85 alpha:1.0],
                                  NSFontAttributeName: [UIFont boldSystemFontOfSize:11.0]}
                       forState:UIControlStateNormal];
    [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor],
                                  NSFontAttributeName: [UIFont boldSystemFontOfSize:11.0]}
                       forState:UIControlStateSelected];
    [seg addTarget:self action:@selector(onTabChanged:) forControlEvents:UIControlEventValueChanged];
    self.tabControl = seg;
    [card addSubview:seg];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [card addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    self.contentStack = stack;
    [scroll addSubview:stack];

    UILabel *st = [[UILabel alloc] init];
    st.translatesAutoresizingMaskIntoConstraints = NO;
    st.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightMedium];
    st.textColor = [UIColor colorWithRed:0.55 green:0.94 blue:0.65 alpha:1.0];
    st.textAlignment = NSTextAlignmentCenter;
    st.numberOfLines = 1;
    self.statusLabel = st;
    [card addSubview:st];

    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:card.topAnchor constant:10],
        [header.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [header.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [header.heightAnchor constraintEqualToConstant:26],

        [title.leadingAnchor constraintEqualToAnchor:header.leadingAnchor],
        [title.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [closeBtn.trailingAnchor constraintEqualToAnchor:header.trailingAnchor],
        [closeBtn.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [quickSaveBtn.trailingAnchor constraintEqualToAnchor:closeBtn.leadingAnchor constant:-10],
        [quickSaveBtn.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [quickSaveBtn.widthAnchor constraintEqualToConstant:104],
        [quickSaveBtn.heightAnchor constraintEqualToConstant:24],

        [seg.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:8],
        [seg.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [seg.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [seg.heightAnchor constraintEqualToConstant:30],

        [st.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-8],
        [st.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [st.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [st.heightAnchor constraintEqualToConstant:18],

        [scroll.topAnchor constraintEqualToAnchor:seg.bottomAnchor constant:10],
        [scroll.bottomAnchor constraintEqualToAnchor:st.topAnchor constant:-6],
        [scroll.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [scroll.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],

        [stack.topAnchor constraintEqualToAnchor:scroll.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-6],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor],
    ]];

    self.overlayView = overlay;
    [hostView addSubview:overlay];
    [hostView bringSubviewToFront:overlay];

    [self rebuildTabContent];
}

- (void)dismissConfirmModal {
    [self.confirmModalView removeFromSuperview];
    self.confirmModalView = nil;
    self.pendingConfirmBlock = nil;
}

- (void)showConfirmTitle:(NSString *)titleText
                 message:(NSString *)msgText
             confirmText:(NSString *)confirmTitle
             confirmColor:(UIColor *)confirmBg
               onConfirm:(void (^)(void))block {
    if (!self.overlayView) return;
    [self dismissConfirmModal];
    [self.overlayView endEditing:YES];

    self.pendingConfirmBlock = block;

    UIView *dim = [[UIView alloc] initWithFrame:self.overlayView.bounds];
    dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    dim.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.62];

    UIView *box = [[UIView alloc] init];
    box.translatesAutoresizingMaskIntoConstraints = NO;
    box.backgroundColor = [UIColor colorWithRed:0.10 green:0.15 blue:0.13 alpha:0.98];
    box.layer.cornerRadius = 12;
    box.layer.borderWidth = 1.2;
    box.layer.borderColor = [UIColor colorWithRed:1.0 green:0.82 blue:0.30 alpha:0.80].CGColor;
    [dim addSubview:box];

    UILabel *tLbl = [[UILabel alloc] init];
    tLbl.translatesAutoresizingMaskIntoConstraints = NO;
    tLbl.text = titleText;
    tLbl.font = [UIFont boldSystemFontOfSize:14.0];
    tLbl.textColor = [UIColor colorWithRed:1.0 green:0.88 blue:0.35 alpha:1.0];
    tLbl.textAlignment = NSTextAlignmentCenter;
    [box addSubview:tLbl];

    UILabel *mLbl = [[UILabel alloc] init];
    mLbl.translatesAutoresizingMaskIntoConstraints = NO;
    mLbl.text = msgText;
    mLbl.font = [UIFont systemFontOfSize:12.0];
    mLbl.textColor = [UIColor colorWithWhite:0.90 alpha:1.0];
    mLbl.textAlignment = NSTextAlignmentLeft;
    mLbl.numberOfLines = 0;
    [box addSubview:mLbl];

    UIButton *btnCancel = [UIButton buttonWithType:UIButtonTypeSystem];
    btnCancel.translatesAutoresizingMaskIntoConstraints = NO;
    [btnCancel setTitle:@"取消" forState:UIControlStateNormal];
    [btnCancel setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnCancel.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
    btnCancel.backgroundColor = [UIColor colorWithWhite:0.30 alpha:1.0];
    btnCancel.layer.cornerRadius = 7;
    [btnCancel addTarget:self action:@selector(dismissConfirmModal) forControlEvents:UIControlEventTouchUpInside];

    UIButton *btnOk = [UIButton buttonWithType:UIButtonTypeSystem];
    btnOk.translatesAutoresizingMaskIntoConstraints = NO;
    [btnOk setTitle:confirmTitle forState:UIControlStateNormal];
    [btnOk setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnOk.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
    btnOk.backgroundColor = confirmBg;
    btnOk.layer.cornerRadius = 7;
    [btnOk addTarget:self action:@selector(onTapConfirmModalOK) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *btnRow = [[UIStackView alloc] initWithArrangedSubviews:@[btnCancel, btnOk]];
    btnRow.translatesAutoresizingMaskIntoConstraints = NO;
    btnRow.axis = UILayoutConstraintAxisHorizontal;
    btnRow.spacing = 10;
    btnRow.distribution = UIStackViewDistributionFillEqually;
    [box addSubview:btnRow];

    CGFloat boxW = MIN(360.0, self.overlayView.bounds.size.width - 40.0);
    [NSLayoutConstraint activateConstraints:@[
        [box.centerXAnchor constraintEqualToAnchor:dim.centerXAnchor],
        [box.centerYAnchor constraintEqualToAnchor:dim.centerYAnchor],
        [box.widthAnchor constraintEqualToConstant:boxW],

        [tLbl.topAnchor constraintEqualToAnchor:box.topAnchor constant:14],
        [tLbl.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:14],
        [tLbl.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-14],

        [mLbl.topAnchor constraintEqualToAnchor:tLbl.bottomAnchor constant:10],
        [mLbl.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:14],
        [mLbl.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-14],

        [btnRow.topAnchor constraintEqualToAnchor:mLbl.bottomAnchor constant:14],
        [btnRow.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:14],
        [btnRow.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-14],
        [btnRow.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-14],
        [btnRow.heightAnchor constraintEqualToConstant:34],
    ]];

    self.confirmModalView = dim;
    [self.overlayView addSubview:dim];
}

- (void)onTapConfirmModalOK {
    void (^blk)(void) = self.pendingConfirmBlock;
    [self dismissConfirmModal];
    if (blk) blk();
}

- (void)dismissPanel {
    [self dismissConfirmModal];
    [self.overlayView endEditing:YES];
    [self.overlayView removeFromSuperview];
    self.overlayView = nil;
    self.contentStack = nil;
    self.tfSun = nil;
    self.tfPlantName = nil;
    self.tfPieceCount = nil;
    self.tfBOLevel = nil;
    self.tfPVPLevel = nil;
    self.tfCoins = nil;
    self.tfGems = nil;
    self.tfRechargeGems = nil;
    self.tfRewardType = nil;
    self.tfRewardItem = nil;
    self.tfRewardCount = nil;
    self.tfNewSlotName = nil;

    [self restoreGameKeyWindow];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if (self.confirmModalView) return NO;
    UIView *v = touch.view;
    while (v && v != self.overlayView) {
        if ([v isKindOfClass:[UIControl class]] || [v isKindOfClass:[UITextField class]]) {
            return NO;
        }
        v = v.superview;
    }
    return YES;
}

- (void)onTapBackground:(UITapGestureRecognizer *)tap {
    if (self.confirmModalView) return;
    UIView *card = [self.overlayView viewWithTag:9527];
    CGPoint pt = [tap locationInView:self.overlayView];
    if (card && !CGRectContainsPoint(card.frame, pt)) {
        [self dismissPanel];
    } else {
        [self.overlayView endEditing:YES];
    }
}

- (void)onTabChanged:(UISegmentedControl *)seg {
    self.selectedTab = seg.selectedSegmentIndex;
    [self.overlayView endEditing:YES];
    [self rebuildTabContent];
}

- (void)setStatus:(NSString *)text isError:(BOOL)isError {
    if (!self.statusLabel) return;
    self.statusLabel.text = text;
    self.statusLabel.textColor = isError
        ? [UIColor colorWithRed:1.0 green:0.55 blue:0.45 alpha:1.0]
        : [UIColor colorWithRed:0.55 green:0.94 blue:0.65 alpha:1.0];
}

- (BOOL)textFieldShouldBeginEditing:(UITextField *)textField {
    // 仅在点击输入框准备打字时临时放开 keyWindow 门控
    if (self.hudWindow) {
        self.hudWindow.allowKeyWindow = YES;
        if (!self.hudWindow.isKeyWindow) {
            [self.hudWindow makeKeyWindow];
        }
    }
    return YES;
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    // 输入完成后立刻关闭 keyWindow 门控并归还焦点给游戏主窗口
    [self restoreGameKeyWindow];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

#pragma mark - 通用控件构造器

- (UILabel *)makeSectionHeader:(NSString *)text {
    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = [NSString stringWithFormat:@"  %@", text];
    lbl.font = [UIFont boldSystemFontOfSize:11.5];
    lbl.textColor = [UIColor colorWithRed:1.0 green:0.86 blue:0.35 alpha:1.0];
    lbl.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.07];
    lbl.layer.cornerRadius = 5;
    lbl.clipsToBounds = YES;
    [lbl.heightAnchor constraintEqualToConstant:22].active = YES;
    return lbl;
}

- (UITextField *)makeTextField:(NSString *)value placeholder:(NSString *)ph numeric:(BOOL)numeric enabled:(BOOL)enabled {
    UITextField *tf = [[UITextField alloc] init];
    tf.translatesAutoresizingMaskIntoConstraints = NO;
    tf.text = value;
    tf.placeholder = ph;
    tf.enabled = enabled;
    tf.keyboardType = numeric ? UIKeyboardTypeNumberPad : UIKeyboardTypeDefault;
    tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    tf.autocorrectionType = UITextAutocorrectionTypeNo;
    tf.returnKeyType = UIReturnKeyDone;
    tf.delegate = self;
    tf.font = [UIFont monospacedDigitSystemFontOfSize:12.0 weight:UIFontWeightSemibold];
    tf.textColor = enabled ? [UIColor whiteColor] : [UIColor colorWithWhite:0.55 alpha:1.0];
    tf.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    tf.layer.cornerRadius = 6;
    tf.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 1)];
    tf.leftViewMode = UITextFieldViewModeAlways;
    return tf;
}

- (UIView *)buildInputRow:(NSString *)labelText
                 fieldOut:(UITextField * __strong *)fieldOut
                    value:(NSString *)val
                  btn1Txt:(NSString *)btn1Txt
                  btn1Tag:(NSInteger)btn1Tag
                  btn2Txt:(NSString *)btn2Txt
                  btn2Tag:(NSInteger)btn2Tag
                  numeric:(BOOL)numeric
                  enabled:(BOOL)enabled {
    UIView *row = [[UIView alloc] init];
    row.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = labelText;
    lbl.font = [UIFont boldSystemFontOfSize:12.0];
    lbl.textColor = [UIColor whiteColor];
    [row addSubview:lbl];

    UITextField *tf = [self makeTextField:val placeholder:@"" numeric:numeric enabled:enabled];
    [row addSubview:tf];
    if (fieldOut) *fieldOut = tf;

    UIButton *b1 = [self makeSmallButton:btn1Txt tag:btn1Tag bg:[UIColor colorWithRed:0.20 green:0.65 blue:0.36 alpha:1.0] fg:[UIColor whiteColor] enabled:enabled];
    UIButton *b2 = [self makeSmallButton:btn2Txt tag:btn2Tag bg:[UIColor colorWithRed:0.24 green:0.50 blue:0.84 alpha:1.0] fg:[UIColor whiteColor] enabled:enabled];
    [row addSubview:b1];
    [row addSubview:b2];

    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintEqualToConstant:34],
        [lbl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [lbl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [lbl.widthAnchor constraintEqualToConstant:66],

        [b2.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [b2.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [b2.widthAnchor constraintEqualToConstant:62],
        [b2.heightAnchor constraintEqualToConstant:29],

        [b1.trailingAnchor constraintEqualToAnchor:b2.leadingAnchor constant:-6],
        [b1.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [b1.widthAnchor constraintEqualToConstant:52],
        [b1.heightAnchor constraintEqualToConstant:29],

        [tf.leadingAnchor constraintEqualToAnchor:lbl.trailingAnchor constant:6],
        [tf.trailingAnchor constraintEqualToAnchor:b1.leadingAnchor constant:-6],
        [tf.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [tf.heightAnchor constraintEqualToConstant:29],
    ]];
    return row;
}

- (UIButton *)makeSmallButton:(NSString *)title tag:(NSInteger)tag bg:(UIColor *)bg fg:(UIColor *)fg enabled:(BOOL)enabled {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    btn.tag = tag;
    btn.enabled = enabled;
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:fg forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    btn.backgroundColor = enabled ? bg : [UIColor colorWithWhite:0.25 alpha:0.65];
    btn.layer.cornerRadius = 6;
    [btn addTarget:self action:@selector(onTapAction:) forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (UIButton *)makeWideButton:(NSString *)title tag:(NSInteger)tag bg:(UIColor *)bg fg:(UIColor *)fg enabled:(BOOL)enabled {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    btn.tag = tag;
    btn.enabled = enabled;
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:fg forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
    btn.backgroundColor = enabled ? bg : [UIColor colorWithWhite:0.25 alpha:0.65];
    btn.layer.cornerRadius = 7;
    [btn addTarget:self action:@selector(onTapAction:) forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (UIView *)buildSwitchRow:(NSString *)title
                  subtitle:(NSString *)subtitle
                      isOn:(BOOL)isOn
                       tag:(NSInteger)tag
                    action:(SEL)action
                   enabled:(BOOL)enabled {
    UIView *row = [[UIView alloc] init];
    row.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = subtitle.length ? [NSString stringWithFormat:@"%@  ·  %@", title, subtitle] : title;
    lbl.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightMedium];
    lbl.textColor = enabled ? [UIColor colorWithWhite:0.93 alpha:1.0] : [UIColor colorWithWhite:0.52 alpha:1.0];
    [row addSubview:lbl];

    UISwitch *sw = [[UISwitch alloc] init];
    sw.translatesAutoresizingMaskIntoConstraints = NO;
    sw.on = isOn;
    sw.enabled = enabled;
    sw.tag = tag;
    sw.onTintColor = [UIColor colorWithRed:0.24 green:0.78 blue:0.42 alpha:1.0];
    sw.transform = CGAffineTransformMakeScale(0.80, 0.80);
    [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [row addSubview:sw];

    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintEqualToConstant:29],
        [lbl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [lbl.trailingAnchor constraintLessThanOrEqualToAnchor:sw.leadingAnchor constant:-6],
        [lbl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [sw.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [sw.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
    ]];
    return row;
}

- (UIStackView *)makeButtonPair:(UIButton *)left right:(UIButton *)right {
    UIStackView *h = [[UIStackView alloc] initWithArrangedSubviews:@[left, right]];
    h.axis = UILayoutConstraintAxisHorizontal;
    h.spacing = 8;
    h.distribution = UIStackViewDistributionFillEqually;
    h.translatesAutoresizingMaskIntoConstraints = NO;
    [h.heightAnchor constraintEqualToConstant:34].active = YES;
    return h;
}

#pragma mark - 六分页内容渲染

- (void)rebuildTabContent {
    for (UIView *v in [self.contentStack.arrangedSubviews copy]) {
        [self.contentStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }

    switch (self.selectedTab) {
        case 0: [self buildBattleTab]; break;
        case 1: [self buildCheatTab]; break;
        case 2: [self buildPlantTab]; break;
        case 3: [self buildPassTab]; break;
        case 4: [self buildResourceTab]; break;
        default: [self buildSaveSlotTab]; break;
    }
}

- (void)buildBattleTab {
    BOOL inBoard = pvz2_engine_in_board();
    BOOL hasProf = pvz2_engine_has_profile();
    int32_t curSun = inBoard ? pvz2_engine_get_sun() : 0;
    int32_t activeTut = pvz2_engine_get_active_tutorial();
    int32_t tutState  = pvz2_engine_get_tutorial_state();
    BOOL inTut = pvz2_engine_is_in_tutorial();

    // 首页最上方第一眼直达：新开局 + 多存档自由切换快捷栏
    NSArray<NSDictionary<NSString *, id> *> *slots = pvz2_engine_list_save_slots();
    NSString *curSlotName = @"主存档";
    for (NSDictionary *s in slots) {
        if ([s[@"active"] boolValue]) {
            curSlotName = s[@"name"] ?: curSlotName;
            break;
        }
    }
    [self.contentStack addArrangedSubview:[self makeSectionHeader:[NSString stringWithFormat:@"新开局与多存档（当前：%@ · 共 %lu 个槽位）", curSlotName, (unsigned long)slots.count]]];
    UIButton *bHomeNew  = [self makeWideButton:@"一键新开局（全新存档）" tag:801 bg:[UIColor colorWithRed:0.92 green:0.54 blue:0.12 alpha:1.0] fg:[UIColor whiteColor] enabled:YES];
    UIButton *bHomeSlot = [self makeWideButton:[NSString stringWithFormat:@"切换之前的存档 (%lu)", (unsigned long)slots.count] tag:416 bg:[UIColor colorWithRed:0.20 green:0.52 blue:0.86 alpha:1.0] fg:[UIColor whiteColor] enabled:YES];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bHomeNew right:bHomeSlot]];

    NSString *tutBanner = inTut
        ? [NSString stringWithFormat:@"新手引导护盾（正在播放引导#%d 临时避让中 · 主线%d/18）", activeTut, tutState]
        : [NSString stringWithFormat:@"新手引导护盾（空闲 · 全部功能100%%生效中 · 主线%d/18）", tutState];
    [self.contentStack addArrangedSubview:[self makeSectionHeader:tutBanner]];

    [self.contentStack addArrangedSubview:[self buildSwitchRow:@"新手教程防卡死护盾"
                                                      subtitle:@"仅在强引导遮罩弹出时临时避让"
                                                          isOn:pvz2_engine_get_tutorial_guard()
                                                           tag:203
                                                        action:@selector(onToggleBattleSwitch:)
                                                       enabled:YES]];

    UIButton *bSkipCur = [self makeWideButton:@"跳过当前卡住的教程" tag:110 bg:[UIColor colorWithRed:0.86 green:0.52 blue:0.14 alpha:1.0] fg:[UIColor whiteColor] enabled:hasProf];
    UIButton *bSkipAll = [self makeWideButton:@"完成全部主线教程并存档" tag:111 bg:[UIColor colorWithRed:0.22 green:0.56 blue:0.82 alpha:1.0] fg:[UIColor whiteColor] enabled:hasProf];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bSkipCur right:bSkipAll]];

    [self.contentStack addArrangedSubview:[self makeSectionHeader:@"局内战斗与零跳板持续护航（原版直签100%生效）"]];

    [self.contentStack addArrangedSubview:[self buildInputRow:@"局内阳光"
                                                     fieldOut:&_tfSun
                                                        value:inBoard ? [NSString stringWithFormat:@"%d", curSun] : @"等待开战"
                                                      btn1Txt:@"设置"
                                                      btn1Tag:101
                                                      btn2Txt:@"+5000"
                                                      btn2Tag:102
                                                      numeric:YES
                                                      enabled:inBoard]];

    [self.contentStack addArrangedSubview:[self buildSwitchRow:@"锁定无限阳光"
                                                      subtitle:@"对局中自动维持 9900"
                                                          isOn:pvz2_engine_get_lock_sun()
                                                           tag:201
                                                        action:@selector(onToggleBattleSwitch:)
                                                       enabled:YES]];

    [self.contentStack addArrangedSubview:[self buildSwitchRow:@"自动全屏秒杀护航"
                                                      subtitle:@"自动秒杀一切进场僵尸(免跳板)"
                                                          isOn:pvz2_engine_get_auto_kill_zombies()
                                                           tag:204
                                                        action:@selector(onToggleBattleSwitch:)
                                                       enabled:YES]];

    [self.contentStack addArrangedSubview:[self buildSwitchRow:@"无限大招脉冲"
                                                      subtitle:@"每2.4s自动全场植物放大招(免跳板)"
                                                          isOn:pvz2_engine_get_auto_plantfood_loop()
                                                           tag:205
                                                        action:@selector(onToggleBattleSwitch:)
                                                       enabled:YES]];

    [self.contentStack addArrangedSubview:[self buildSwitchRow:@"暂停僵尸刷波"
                                                      subtitle:@"停止刷新新波次"
                                                          isOn:inBoard ? pvz2_engine_get_wave_paused() : NO
                                                           tag:202
                                                        action:@selector(onToggleBattleSwitch:)
                                                       enabled:inBoard]];

    UIView *speedWrap = [[UIView alloc] init];
    speedWrap.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *sLbl = [[UILabel alloc] init];
    sLbl.translatesAutoresizingMaskIntoConstraints = NO;
    sLbl.text = @"全局变速";
    sLbl.font = [UIFont boldSystemFontOfSize:12.0];
    sLbl.textColor = [UIColor whiteColor];
    [speedWrap addSubview:sLbl];

    UISegmentedControl *spd = [[UISegmentedControl alloc] initWithItems:@[@"0.5x", @"1x", @"2x", @"3x", @"5x"]];
    spd.translatesAutoresizingMaskIntoConstraints = NO;
    float curScale = pvz2_engine_get_time_scale();
    NSInteger idx = 1;
    if (curScale < 0.75f) idx = 0;
    else if (curScale < 1.5f) idx = 1;
    else if (curScale < 2.5f) idx = 2;
    else if (curScale < 4.0f) idx = 3;
    else idx = 4;
    spd.selectedSegmentIndex = idx;
    spd.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    if (@available(iOS 13.0, *)) {
        spd.selectedSegmentTintColor = [UIColor colorWithRed:0.95 green:0.65 blue:0.15 alpha:1.0];
    }
    [spd setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor],
                                  NSFontAttributeName: [UIFont boldSystemFontOfSize:11.5]}
                       forState:UIControlStateNormal];
    [spd addTarget:self action:@selector(onSpeedChanged:) forControlEvents:UIControlEventValueChanged];
    self.speedControl = spd;
    [speedWrap addSubview:spd];

    [NSLayoutConstraint activateConstraints:@[
        [speedWrap.heightAnchor constraintEqualToConstant:32],
        [sLbl.leadingAnchor constraintEqualToAnchor:speedWrap.leadingAnchor],
        [sLbl.centerYAnchor constraintEqualToAnchor:speedWrap.centerYAnchor],
        [sLbl.widthAnchor constraintEqualToConstant:62],
        [spd.leadingAnchor constraintEqualToAnchor:sLbl.trailingAnchor constant:6],
        [spd.trailingAnchor constraintEqualToAnchor:speedWrap.trailingAnchor],
        [spd.centerYAnchor constraintEqualToAnchor:speedWrap.centerYAnchor],
        [spd.heightAnchor constraintEqualToConstant:28],
    ]];
    [self.contentStack addArrangedSubview:speedWrap];

    UIButton *bKill = [self makeWideButton:@"一键清屏秒杀僵尸" tag:103 bg:[UIColor colorWithRed:0.85 green:0.25 blue:0.25 alpha:1.0] fg:[UIColor whiteColor] enabled:inBoard];
    UIButton *bPF   = [self makeWideButton:@"全场植物集体大招" tag:104 bg:[UIColor colorWithRed:0.18 green:0.66 blue:0.38 alpha:1.0] fg:[UIColor whiteColor] enabled:inBoard];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bKill right:bPF]];

    UIButton *bWave = [self makeWideButton:@"立即触发下一波" tag:105 bg:[UIColor colorWithRed:0.20 green:0.48 blue:0.86 alpha:1.0] fg:[UIColor whiteColor] enabled:inBoard];
    UIButton *bRnd  = [self makeWideButton:@"全场随机铺植物" tag:107 bg:[UIColor colorWithRed:0.55 green:0.36 blue:0.82 alpha:1.0] fg:[UIColor whiteColor] enabled:inBoard];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bWave right:bRnd]];

    UIButton *bClrP = [self makeWideButton:@"清除全场植物" tag:108 bg:[UIColor colorWithRed:0.62 green:0.32 blue:0.22 alpha:1.0] fg:[UIColor whiteColor] enabled:inBoard];
    UIButton *bMow  = [self makeWideButton:@"移除全部小推车" tag:109 bg:[UIColor colorWithRed:0.42 green:0.38 blue:0.30 alpha:1.0] fg:[UIColor whiteColor] enabled:inBoard];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bClrP right:bMow]];

    UIButton *bFPS     = [self makeWideButton:@"切换 FPS 性能浮标" tag:106 bg:[UIColor colorWithRed:0.32 green:0.36 blue:0.44 alpha:1.0] fg:[UIColor whiteColor] enabled:inBoard];
    UIButton *bRestart = [self makeWideButton:@"安全重启应用(急救)" tag:112 bg:[UIColor colorWithRed:0.58 green:0.24 blue:0.24 alpha:1.0] fg:[UIColor whiteColor] enabled:YES];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bFPS right:bRestart]];

    [self setStatus:inBoard ? @"当前对局已激活（状态=Playing），全部功能就绪" : @"等待进入对局开战（过场/选卡/教程期自动保护防误触）" isError:NO];
}

- (void)buildCheatTab {
    BOOL bridgeOK = pvz2_engine_is_cheat_bridge_active();
    PvZ2CheatFlags flags = pvz2_engine_get_cheat_flags();

    UILabel *banner = [[UILabel alloc] init];
    banner.font = [UIFont boldSystemFontOfSize:11.5];
    banner.textAlignment = NSTextAlignmentCenter;
    banner.layer.cornerRadius = 6;
    banner.clipsToBounds = YES;
    banner.translatesAutoresizingMaskIntoConstraints = NO;
    [banner.heightAnchor constraintEqualToConstant:24].active = YES;
    if (bridgeOK) {
        banner.text = @"内置强化桥接：已激活（纯只读无锁回调 · 教程期自动全退避）";
        banner.backgroundColor = [UIColor colorWithRed:0.14 green:0.45 blue:0.24 alpha:0.65];
        banner.textColor = [UIColor colorWithRed:0.70 green:1.0 blue:0.78 alpha:1.0];
    } else {
        banner.text = @"纯 dylib 模式（未打跳板）：其余 5 个分页全部完整可用";
        banner.backgroundColor = [UIColor colorWithRed:0.55 green:0.24 blue:0.14 alpha:0.65];
        banner.textColor = [UIColor colorWithRed:1.0 green:0.84 blue:0.72 alpha:1.0];
    }
    [self.contentStack addArrangedSubview:banner];

    UIButton *bAllOn  = [self makeWideButton:@"安全战斗推荐一键开" tag:301 bg:[UIColor colorWithRed:0.18 green:0.66 blue:0.38 alpha:1.0] fg:[UIColor whiteColor] enabled:bridgeOK];
    UIButton *bAllOff = [self makeWideButton:@"全部关闭" tag:302 bg:[UIColor colorWithRed:0.38 green:0.38 blue:0.42 alpha:1.0] fg:[UIColor whiteColor] enabled:bridgeOK];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bAllOn right:bAllOff]];

    [self.contentStack addArrangedSubview:[self makeSectionHeader:@"核心战斗强化（稳定安全）"]];

    struct { const char *title; const char *sub; PvZ2CheatFlags flag; } combatItems[] = {
        {"0阳光 + 无冷却种植",  "FreePlanting",       PvZ2CheatFlagFreePlanting},
        {"无限能量豆",          "UnlimitedPlantfood", PvZ2CheatFlagUnlimitedPlantfood},
        {"植物无敌",            "InvinciblePlants",   PvZ2CheatFlagInvinciblePlants},
        {"全僵尸必掉能量豆",    "PlantfoodZombies",   PvZ2CheatFlagPlantfoodZombies},
        {"全植物临时 5 阶",     "SetPlantLevel5",     PvZ2CheatFlagSetPlantLevel5},
        {"全植物装扮生效",      "SetPlantAvatar",     PvZ2CheatFlagSetPlantAvatar},
        {"冻结关卡计时器",      "FreezeBoardTimer",   PvZ2CheatFlagFreezeBoardTimer},
        {"显示全屏血条",        "HealthBars",         PvZ2CheatFlagHealthBars},
        {"简单冒险模式",        "EasyAdventure",      PvZ2CheatFlagEasyAdventure},
        {"官方极速动画",        "FastMotion",         PvZ2CheatFlagFastMotion},
    };
    for (size_t i = 0; i < sizeof(combatItems)/sizeof(combatItems[0]); i++) {
        [self.contentStack addArrangedSubview:[self buildSwitchRow:[NSString stringWithUTF8String:combatItems[i].title]
                                                          subtitle:[NSString stringWithUTF8String:combatItems[i].sub]
                                                              isOn:((flags & combatItems[i].flag) != 0)
                                                               tag:(NSInteger)combatItems[i].flag
                                                            action:@selector(onToggleCheatFlag:)
                                                           enabled:bridgeOK]];
    }

    [self.contentStack addArrangedSubview:[self makeSectionHeader:@"玩法与世界地图进阶开关"]];

    struct { const char *title; const char *sub; PvZ2CheatFlags flag; } extraItems[] = {
        {"无尽模式快速清波",    "ForceFinishEndlessWave", PvZ2CheatFlagForceFinishEndlessWave},
        {"秘境/搜打撤满稳定度", "SouDaCheMaxStability",   PvZ2CheatFlagSouDaCheMaxStability},
        {"秘境/搜打撤不耗卡",   "SouDaCheNoConsumeCard",  PvZ2CheatFlagSouDaCheNoConsumeCard},
        {"潘妮课堂作弊",        "PennyClassroomCheat",    PvZ2CheatFlagPennyClassroomCheat},
        {"点关直接解锁",        "AutoUnlockMode",         PvZ2CheatFlagAutoUnlockMode},
        {"点关自动普通通关",    "AutoClearMode",          PvZ2CheatFlagAutoClearMode},
        {"点关自动困难通关",    "AutoHardClearMode",      PvZ2CheatFlagAutoHardClearMode},
        {"点关自动满星",        "AutoStarMode",           PvZ2CheatFlagAutoStarMode},
        {"强制解锁僵王关卡",    "ToggleZombossUnlocked",  PvZ2CheatFlagToggleZombossUnlocked},
        {"模拟抽奖/跳过动画",   "FakeLottery",            PvZ2CheatFlagFakeLottery},
        {"官方隐藏左侧调试栏",  "LeftSideCheatUI",        PvZ2CheatFlagLeftSideCheatUI},
    };
    for (size_t i = 0; i < sizeof(extraItems)/sizeof(extraItems[0]); i++) {
        [self.contentStack addArrangedSubview:[self buildSwitchRow:[NSString stringWithUTF8String:extraItems[i].title]
                                                          subtitle:[NSString stringWithUTF8String:extraItems[i].sub]
                                                              isOn:((flags & extraItems[i].flag) != 0)
                                                               tag:(NSInteger)extraItems[i].flag
                                                            action:@selector(onToggleCheatFlag:)
                                                           enabled:bridgeOK]];
    }

    [self setStatus:bridgeOK ? @"跳板零 C++ 重入锁，新手教程期自动退避绝不卡死" : @"纯 dylib 模式下未激活跳板，其余 5 个分页不受影响" isError:!bridgeOK];
}

- (void)buildPlantTab {
    BOOL hasProf = pvz2_engine_has_profile();
    BOOL inBoard = pvz2_engine_in_board();
    BOOL busy = pvz2_engine_is_plant_batch_running();
    int32_t totalPlants = pvz2_engine_get_registered_plant_count();
    BOOL canBatch = (hasProf && !inBoard && totalPlants > 0 && !busy);

    [self.contentStack addArrangedSubview:[self makeSectionHeader:[NSString stringWithFormat:@"全图鉴防卡顿分帧养成（可用植物：%d 种 · 仅大厅执行）", totalPlants]]];

    UIButton *bUnlockAll = [self makeWideButton:@"一键永久解锁全部植物" tag:701 bg:[UIColor colorWithRed:0.18 green:0.66 blue:0.38 alpha:1.0] fg:[UIColor whiteColor] enabled:canBatch];
    UIButton *bMaxLv5    = [self makeWideButton:@"全植物永久满 5 阶" tag:702 bg:[UIColor colorWithRed:0.94 green:0.62 blue:0.14 alpha:1.0] fg:[UIColor colorWithRed:0.10 green:0.10 blue:0.12 alpha:1.0] enabled:canBatch];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bUnlockAll right:bMaxLv5]];

    UIButton *bMaxPcs = [self makeWideButton:@"全植物碎片 9999" tag:703 bg:[UIColor colorWithRed:0.20 green:0.52 blue:0.88 alpha:1.0] fg:[UIColor whiteColor] enabled:canBatch];
    UIButton *bMaxAvt = [self makeWideButton:@"全装扮碎片 9999" tag:704 bg:[UIColor colorWithRed:0.60 green:0.34 blue:0.84 alpha:1.0] fg:[UIColor whiteColor] enabled:canBatch];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bMaxPcs right:bMaxAvt]];

    if (busy) {
        UIButton *bStop = [self makeWideButton:@"中止当前批量写入" tag:709 bg:[UIColor colorWithRed:0.82 green:0.24 blue:0.22 alpha:1.0] fg:[UIColor whiteColor] enabled:YES];
        [bStop.heightAnchor constraintEqualToConstant:32].active = YES;
        [self.contentStack addArrangedSubview:bStop];
    }

    [self.contentStack addArrangedSubview:[self makeSectionHeader:@"指定单株植物精准养成（英文代号）"]];

    [self.contentStack addArrangedSubview:[self buildInputRow:@"植物代号"
                                                     fieldOut:&_tfPlantName
                                                        value:@"peashooter"
                                                      btn1Txt:@"满5阶"
                                                      btn1Tag:705
                                                      btn2Txt:@"999碎"
                                                      btn2Tag:706
                                                      numeric:NO
                                                      enabled:(hasProf && !busy)]];

    [self.contentStack addArrangedSubview:[self buildInputRow:@"碎片数量"
                                                     fieldOut:&_tfPieceCount
                                                        value:@"9999"
                                                      btn1Txt:@"刷植物"
                                                      btn1Tag:707
                                                      btn2Txt:@"刷装扮"
                                                      btn2Tag:708
                                                      numeric:YES
                                                      enabled:(hasProf && !busy)]];

    if (busy) {
        [self setStatus:@"正在平滑分帧写入中（每40ms/2株），请保持在大厅..." isError:NO];
    } else if (inBoard) {
        [self setStatus:@"战斗中已自动锁定全植物批处理，请退回大厅再批量修改" isError:NO];
    } else if (!hasProf) {
        [self setStatus:@"等待进入大厅加载档案后再操作" isError:YES];
    } else {
        [self setStatus:@"建议先前往「存档」页另存槽位，再一键拉满全植物" isError:NO];
    }
}

- (void)buildPassTab {
    PvZ2PassStatus bo = pvz2_engine_get_battle_order_status();
    PvZ2PassStatus pvp = pvz2_engine_get_pvp_pass_status();
    BOOL hasProf = pvz2_engine_has_profile();
    uint32_t privMask = hasProf ? pvz2_engine_get_privilege_mask() : 0;

    [self.contentStack addArrangedSubview:[self makeSectionHeader:@"防联网覆盖锁定（推荐开启 · 打开战令直接领奖）"]];
    [self.contentStack addArrangedSubview:[self buildSwitchRow:@"持续锁定双通行证满级豪华"
                                                      subtitle:@"每0.6s维持Lv.100+豪华+0钻秒杀"
                                                          isOn:pvz2_engine_get_lock_max_passes()
                                                           tag:605
                                                        action:@selector(onTogglePassSwitch:)
                                                       enabled:YES]];

    [self.contentStack addArrangedSubview:[self makeSectionHeader:bo.available
        ? [NSString stringWithFormat:@"战令/通行证 (Lv.%d · 代币:%d · 特权:%@)", bo.level, bo.points, bo.isPrivilege ? @"已开" : @"未开"]
        : @"战令/通行证（请先打开一次战令界面加载数据）"]];

    [self.contentStack addArrangedSubview:[self buildInputRow:@"战令等级"
                                                     fieldOut:&_tfBOLevel
                                                        value:bo.available ? [NSString stringWithFormat:@"%d", bo.level] : @"未加载"
                                                      btn1Txt:@"设置"
                                                      btn1Tag:501
                                                      btn2Txt:@"+50级"
                                                      btn2Tag:502
                                                      numeric:YES
                                                      enabled:bo.available]];

    [self.contentStack addArrangedSubview:[self buildSwitchRow:@"豪华/进阶通行证特权"
                                                      subtitle:@"is_privilege + 秒杀0钻"
                                                          isOn:(bo.available && bo.isPrivilege != 0)
                                                           tag:601
                                                        action:@selector(onTogglePassSwitch:)
                                                       enabled:bo.available]];

    UIButton *bBOMax = [self makeWideButton:@"常规战令一键满级 + 豪华全开" tag:503 bg:[UIColor colorWithRed:0.94 green:0.62 blue:0.14 alpha:1.0] fg:[UIColor colorWithRed:0.10 green:0.10 blue:0.12 alpha:1.0] enabled:bo.available];
    [bBOMax.heightAnchor constraintEqualToConstant:34].active = YES;
    [self.contentStack addArrangedSubview:bBOMax];

    [self.contentStack addArrangedSubview:[self makeSectionHeader:pvp.available
        ? [NSString stringWithFormat:@"PVP 赛季通行证 (Lv.%d · 特权:%@)", pvp.level, pvp.isPrivilege ? @"已开" : @"未开"]
        : @"PVP 赛季通行证（打开 PVP 通行证后加载）"]];

    [self.contentStack addArrangedSubview:[self buildInputRow:@"PVP等级"
                                                     fieldOut:&_tfPVPLevel
                                                        value:pvp.available ? [NSString stringWithFormat:@"%d", pvp.level] : @"未加载"
                                                      btn1Txt:@"设置"
                                                      btn1Tag:504
                                                      btn2Txt:@"一键满级"
                                                      btn2Tag:505
                                                      numeric:YES
                                                      enabled:pvp.available]];

    [self.contentStack addArrangedSubview:[self buildSwitchRow:@"PVP 豪华通行证特权"
                                                      subtitle:@"NewPVPBattlePassData"
                                                          isOn:(pvp.available && pvp.isPrivilege != 0)
                                                           tag:602
                                                        action:@selector(onTogglePassSwitch:)
                                                       enabled:pvp.available]];

    [self.contentStack addArrangedSubview:[self makeSectionHeader:[NSString stringWithFormat:@"月卡与特权卡 (Mask: 0x%X · 教程后开启更稳)", privMask]]];

    [self.contentStack addArrangedSubview:[self buildSwitchRow:@"激活月卡特权"
                                                      subtitle:@"hasMonthCard (bit 1)"
                                                          isOn:((privMask & 0x2u) != 0)
                                                           tag:603
                                                        action:@selector(onTogglePassSwitch:)
                                                       enabled:hasProf]];

    [self.contentStack addArrangedSubview:[self buildSwitchRow:@"激活全特权卡全家桶"
                                                      subtitle:@"月卡/加速/免广/尊享 0x0F"
                                                          isOn:((privMask & 0x0Fu) == 0x0Fu)
                                                           tag:604
                                                        action:@selector(onTogglePassSwitch:)
                                                       enabled:hasProf]];

    [self setStatus:@"提示：月卡自带自动拾取阳光，建议过完新手教程后再激活月卡" isError:NO];
}

- (void)buildResourceTab {
    BOOL hasProf = pvz2_engine_has_profile();
    int32_t coins = hasProf ? pvz2_engine_get_coins() : 0;
    int32_t gems  = hasProf ? pvz2_engine_get_gems()  : 0;

    [self.contentStack addArrangedSubview:[self makeSectionHeader:@"核心货币与解锁"]];

    [self.contentStack addArrangedSubview:[self buildInputRow:@"金币"
                                                     fieldOut:&_tfCoins
                                                        value:hasProf ? [NSString stringWithFormat:@"%d", coins] : @"等待存档"
                                                      btn1Txt:@"设置"
                                                      btn1Tag:401
                                                      btn2Txt:@"+100万"
                                                      btn2Tag:402
                                                      numeric:YES
                                                      enabled:hasProf]];

    [self.contentStack addArrangedSubview:[self buildInputRow:@"总钻石"
                                                     fieldOut:&_tfGems
                                                        value:hasProf ? [NSString stringWithFormat:@"%d", gems] : @"等待存档"
                                                      btn1Txt:@"设置"
                                                      btn1Tag:403
                                                      btn2Txt:@"+10万"
                                                      btn2Tag:404
                                                      numeric:YES
                                                      enabled:hasProf]];

    [self.contentStack addArrangedSubview:[self buildInputRow:@"充值钻石"
                                                     fieldOut:&_tfRechargeGems
                                                        value:hasProf ? @"999999" : @"等待存档"
                                                      btn1Txt:@"设置"
                                                      btn1Tag:408
                                                      btn2Txt:@"拉满"
                                                      btn2Tag:409
                                                      numeric:YES
                                                      enabled:hasProf]];

    UIButton *bMax  = [self makeWideButton:@"货币三项一键全满" tag:405 bg:[UIColor colorWithRed:1.0 green:0.80 blue:0.22 alpha:1.0] fg:[UIColor colorWithRed:0.10 green:0.12 blue:0.14 alpha:1.0] enabled:hasProf];
    UIButton *bKeys = [self makeWideButton:@"全地图钥匙 +99" tag:410 bg:[UIColor colorWithRed:0.20 green:0.52 blue:0.88 alpha:1.0] fg:[UIColor whiteColor] enabled:hasProf];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bMax right:bKeys]];

    UIButton *bStar = [self makeWideButton:@"世界星星 +100" tag:411 bg:[UIColor colorWithRed:0.86 green:0.56 blue:0.16 alpha:1.0] fg:[UIColor whiteColor] enabled:hasProf];
    UIButton *bPow  = [self makeWideButton:@"解锁全部辅助道具" tag:412 bg:[UIColor colorWithRed:0.56 green:0.34 blue:0.82 alpha:1.0] fg:[UIColor whiteColor] enabled:hasProf];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bStar right:bPow]];

    UIButton *bUnl  = [self makeWideButton:@"解锁全部世界关卡" tag:407 bg:[UIColor colorWithRed:0.18 green:0.68 blue:0.42 alpha:1.0] fg:[UIColor whiteColor] enabled:hasProf];
    UIButton *bSave = [self makeWideButton:@"立即写入本地存档" tag:406 bg:[UIColor colorWithRed:0.26 green:0.44 blue:0.72 alpha:1.0] fg:[UIColor whiteColor] enabled:hasProf];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bUnl right:bSave]];

    [self.contentStack addArrangedSubview:[self makeSectionHeader:@"万能发奖器 (AddRewardByTypeName · 点击预设秒填)"]];

    UIStackView *presetRow = [[UIStackView alloc] init];
    presetRow.axis = UILayoutConstraintAxisHorizontal;
    presetRow.spacing = 5;
    presetRow.distribution = UIStackViewDistributionFillEqually;
    presetRow.translatesAutoresizingMaskIntoConstraints = NO;
    [presetRow.heightAnchor constraintEqualToConstant:26].active = YES;
    [presetRow addArrangedSubview:[self makeSmallButton:@"预设:金币" tag:421 bg:[UIColor colorWithWhite:0.24 alpha:1.0] fg:[UIColor whiteColor] enabled:hasProf]];
    [presetRow addArrangedSubview:[self makeSmallButton:@"预设:钻石" tag:422 bg:[UIColor colorWithWhite:0.24 alpha:1.0] fg:[UIColor whiteColor] enabled:hasProf]];
    [presetRow addArrangedSubview:[self makeSmallButton:@"预设:钥匙" tag:423 bg:[UIColor colorWithWhite:0.24 alpha:1.0] fg:[UIColor whiteColor] enabled:hasProf]];
    [presetRow addArrangedSubview:[self makeSmallButton:@"预设:豆芽" tag:424 bg:[UIColor colorWithWhite:0.24 alpha:1.0] fg:[UIColor whiteColor] enabled:hasProf]];
    [self.contentStack addArrangedSubview:presetRow];

    UIStackView *rwRow = [[UIStackView alloc] init];
    rwRow.axis = UILayoutConstraintAxisHorizontal;
    rwRow.spacing = 6;
    rwRow.distribution = UIStackViewDistributionFillEqually;
    rwRow.translatesAutoresizingMaskIntoConstraints = NO;
    [rwRow.heightAnchor constraintEqualToConstant:30].active = YES;

    self.tfRewardType  = [self makeTextField:@"coins" placeholder:@"类型" numeric:NO enabled:hasProf];
    self.tfRewardItem  = [self makeTextField:@"" placeholder:@"物品名(可选)" numeric:NO enabled:hasProf];
    self.tfRewardCount = [self makeTextField:@"9999" placeholder:@"数量" numeric:YES enabled:hasProf];
    [rwRow addArrangedSubview:self.tfRewardType];
    [rwRow addArrangedSubview:self.tfRewardItem];
    [rwRow addArrangedSubview:self.tfRewardCount];
    [self.contentStack addArrangedSubview:rwRow];

    UIButton *bSendRw = [self makeWideButton:@"立即发放到当前存档" tag:413 bg:[UIColor colorWithRed:0.18 green:0.62 blue:0.52 alpha:1.0] fg:[UIColor whiteColor] enabled:hasProf];
    [bSendRw.heightAnchor constraintEqualToConstant:32].active = YES;
    [self.contentStack addArrangedSubview:bSendRw];

    UIButton *bGoSlots = [self makeWideButton:@"前往「存档」分页：新开局 / 多存档自由切换" tag:416 bg:[UIColor colorWithRed:0.32 green:0.48 blue:0.36 alpha:1.0] fg:[UIColor whiteColor] enabled:YES];
    [bGoSlots.heightAnchor constraintEqualToConstant:32].active = YES;
    [self.contentStack addArrangedSubview:bGoSlots];

    [self setStatus:hasProf ? @"已读取当前存档，支持货币/道具/万能发奖" : @"进入大厅后解锁全部档案修改；「存档」页随时可切换" isError:NO];
}

#pragma mark - 分页5：多存档管理 & 一键新开局

- (void)buildSaveSlotTab {
    NSArray<NSDictionary<NSString *, id> *> *slots = pvz2_engine_list_save_slots();
    self.cachedSlots = slots;

    NSString *activeName = @"未命名存档";
    for (NSDictionary *s in slots) {
        if ([s[@"active"] boolValue]) {
            activeName = s[@"name"] ?: activeName;
            break;
        }
    }

    UILabel *banner = [[UILabel alloc] init];
    banner.font = [UIFont boldSystemFontOfSize:11.5];
    banner.textAlignment = NSTextAlignmentCenter;
    banner.layer.cornerRadius = 6;
    banner.clipsToBounds = YES;
    banner.translatesAutoresizingMaskIntoConstraints = NO;
    [banner.heightAnchor constraintEqualToConstant:26].active = YES;
    banner.text = [NSString stringWithFormat:@"当前游玩：%@  |  共 %lu 个存档槽位", activeName, (unsigned long)slots.count];
    banner.backgroundColor = [UIColor colorWithRed:0.14 green:0.45 blue:0.24 alpha:0.65];
    banner.textColor = [UIColor colorWithRed:0.78 green:1.0 blue:0.84 alpha:1.0];
    [self.contentStack addArrangedSubview:banner];

    [self.contentStack addArrangedSubview:[self makeSectionHeader:@"新开局 & 另存槽位（自动保护旧档 · 零覆写重启）"]];

    UITextField *tfName = [self makeTextField:@"" placeholder:@"输入新存档名称（可留空自动命名）" numeric:NO enabled:YES];
    [tfName.heightAnchor constraintEqualToConstant:30].active = YES;
    self.tfNewSlotName = tfName;
    [self.contentStack addArrangedSubview:tfName];

    UIButton *bNewGame = [self makeWideButton:@"一键新开局（全新存档并重启）" tag:801 bg:[UIColor colorWithRed:0.92 green:0.54 blue:0.12 alpha:1.0] fg:[UIColor whiteColor] enabled:YES];
    UIButton *bSnap    = [self makeWideButton:@"另存当前存档为新槽位" tag:802 bg:[UIColor colorWithRed:0.18 green:0.64 blue:0.38 alpha:1.0] fg:[UIColor whiteColor] enabled:YES];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bNewGame right:bSnap]];

    [self.contentStack addArrangedSubview:[self buildSwitchRow:@"新开局同时重置账号缓存"
                                                      subtitle:@"防止云端自动拉回旧档覆盖新开局"
                                                          isOn:pvz2_engine_get_reset_account_on_new_game()
                                                           tag:806
                                                        action:@selector(onToggleBattleSwitch:)
                                                       enabled:YES]];

    UIButton *bSync    = [self makeWideButton:@"同步保存当前进度到本槽位" tag:803 bg:[UIColor colorWithRed:0.22 green:0.48 blue:0.78 alpha:1.0] fg:[UIColor whiteColor] enabled:YES];
    UIButton *bRefresh = [self makeWideButton:@"刷新槽位列表" tag:804 bg:[UIColor colorWithRed:0.34 green:0.38 blue:0.44 alpha:1.0] fg:[UIColor whiteColor] enabled:YES];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bSync right:bRefresh]];

    [self.contentStack addArrangedSubview:[self makeSectionHeader:pvz2_engine_get_save_dir_summary()]];

    for (NSUInteger i = 0; i < slots.count; i++) {
        [self.contentStack addArrangedSubview:[self buildSlotCard:slots[i] index:i]];
    }

    [self setStatus:@"切换或新开局均会自动先保全当前进度再重启，重开游戏即生效" isError:NO];
}

- (UIView *)buildSlotCard:(NSDictionary<NSString *, id> *)slot index:(NSUInteger)idx {
    BOOL isActive = [slot[@"active"] boolValue];
    BOOL isFresh  = [slot[@"isFresh"] boolValue];
    NSString *name = slot[@"name"] ?: @"未命名存档";
    NSString *updated = slot[@"updatedAt"] ?: @"--";
    NSInteger coins = [slot[@"coins"] integerValue];
    NSInteger gems  = [slot[@"gems"] integerValue];
    NSInteger tut   = [slot[@"tutorialState"] integerValue];
    NSInteger fCnt  = [slot[@"fileCount"] integerValue];
    double kb       = [slot[@"sizeKB"] doubleValue];

    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = isActive
        ? [UIColor colorWithRed:0.12 green:0.24 blue:0.17 alpha:0.95]
        : [UIColor colorWithWhite:1.0 alpha:0.06];
    card.layer.cornerRadius = 8;
    card.layer.borderWidth = isActive ? 1.2 : 0.7;
    card.layer.borderColor = isActive
        ? [UIColor colorWithRed:0.34 green:0.88 blue:0.46 alpha:0.85].CGColor
        : [UIColor colorWithWhite:1.0 alpha:0.14].CGColor;

    UILabel *nameLbl = [[UILabel alloc] init];
    nameLbl.translatesAutoresizingMaskIntoConstraints = NO;
    nameLbl.text = isActive ? [NSString stringWithFormat:@"[当前] %@", name] : name;
    nameLbl.font = [UIFont boldSystemFontOfSize:12.5];
    nameLbl.textColor = isActive
        ? [UIColor colorWithRed:0.65 green:1.0 blue:0.74 alpha:1.0]
        : [UIColor whiteColor];
    [card addSubview:nameLbl];

    NSString *metaText = nil;
    if (isFresh && fCnt == 0) {
        metaText = [NSString stringWithFormat:@"全新空白存档  ·  创建于 %@", updated];
    } else if (coins >= 0 && gems >= 0) {
        metaText = [NSString stringWithFormat:@"金币:%ld  钻:%ld  主线:%ld/18  (%ld文件 %.0fKB · %@)",
                    (long)coins, (long)gems, (long)MAX(0, tut), (long)fCnt, kb, updated];
    } else {
        metaText = [NSString stringWithFormat:@"%ld 个存档文件 (%.1f KB)  ·  更新于 %@", (long)fCnt, kb, updated];
    }

    UILabel *metaLbl = [[UILabel alloc] init];
    metaLbl.translatesAutoresizingMaskIntoConstraints = NO;
    metaLbl.text = metaText;
    metaLbl.font = [UIFont systemFontOfSize:10.5];
    metaLbl.textColor = [UIColor colorWithWhite:0.78 alpha:1.0];
    metaLbl.numberOfLines = 2;
    [card addSubview:metaLbl];

    if (isActive) {
        UIButton *bSyncNow = [self makeSmallButton:@"同步"
                                               tag:803
                                                bg:[UIColor colorWithRed:0.20 green:0.60 blue:0.36 alpha:1.0]
                                                fg:[UIColor whiteColor]
                                           enabled:YES];
        UIButton *bRename  = [self makeSmallButton:@"改名"
                                               tag:805
                                                bg:[UIColor colorWithRed:0.34 green:0.44 blue:0.62 alpha:1.0]
                                                fg:[UIColor whiteColor]
                                           enabled:YES];
        [card addSubview:bSyncNow];
        [card addSubview:bRename];

        [NSLayoutConstraint activateConstraints:@[
            [bSyncNow.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-8],
            [bSyncNow.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
            [bSyncNow.widthAnchor constraintEqualToConstant:44],
            [bSyncNow.heightAnchor constraintEqualToConstant:28],

            [bRename.trailingAnchor constraintEqualToAnchor:bSyncNow.leadingAnchor constant:-5],
            [bRename.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
            [bRename.widthAnchor constraintEqualToConstant:44],
            [bRename.heightAnchor constraintEqualToConstant:28],

            [nameLbl.topAnchor constraintEqualToAnchor:card.topAnchor constant:8],
            [nameLbl.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10],
            [nameLbl.trailingAnchor constraintLessThanOrEqualToAnchor:bRename.leadingAnchor constant:-8],

            [metaLbl.topAnchor constraintEqualToAnchor:nameLbl.bottomAnchor constant:3],
            [metaLbl.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10],
            [metaLbl.trailingAnchor constraintLessThanOrEqualToAnchor:bRename.leadingAnchor constant:-8],
            [metaLbl.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-8],
        ]];
    } else {
        // tag 编码: 2000 + idx = 切换; 3000 + idx = 删除
        UIButton *bSwitch = [self makeSmallButton:@"切换"
                                              tag:(NSInteger)(2000 + idx)
                                               bg:[UIColor colorWithRed:0.20 green:0.52 blue:0.88 alpha:1.0]
                                               fg:[UIColor whiteColor]
                                          enabled:YES];
        UIButton *bDel    = [self makeSmallButton:@"删"
                                              tag:(NSInteger)(3000 + idx)
                                               bg:[UIColor colorWithRed:0.68 green:0.22 blue:0.22 alpha:1.0]
                                               fg:[UIColor whiteColor]
                                          enabled:YES];
        [card addSubview:bSwitch];
        [card addSubview:bDel];

        [NSLayoutConstraint activateConstraints:@[
            [bDel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-8],
            [bDel.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
            [bDel.widthAnchor constraintEqualToConstant:30],
            [bDel.heightAnchor constraintEqualToConstant:28],

            [bSwitch.trailingAnchor constraintEqualToAnchor:bDel.leadingAnchor constant:-5],
            [bSwitch.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
            [bSwitch.widthAnchor constraintEqualToConstant:48],
            [bSwitch.heightAnchor constraintEqualToConstant:28],

            [nameLbl.topAnchor constraintEqualToAnchor:card.topAnchor constant:8],
            [nameLbl.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10],
            [nameLbl.trailingAnchor constraintLessThanOrEqualToAnchor:bSwitch.leadingAnchor constant:-8],

            [metaLbl.topAnchor constraintEqualToAnchor:nameLbl.bottomAnchor constant:3],
            [metaLbl.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10],
            [metaLbl.trailingAnchor constraintLessThanOrEqualToAnchor:bSwitch.leadingAnchor constant:-8],
            [metaLbl.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-8],
        ]];
    }

    return card;
}

#pragma mark - 交互事件

- (void)onToggleBattleSwitch:(UISwitch *)sw {
    if (sw.tag == 201) {
        pvz2_engine_set_lock_sun(sw.isOn);
        if (pvz2_engine_in_board() && self.tfSun) {
            self.tfSun.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_sun()];
        }
        [self setStatus:sw.isOn ? @"已开启无限阳光自动维持 (9900，教程/小游戏期自动避让)" : @"已关闭阳光锁定" isError:NO];
    } else if (sw.tag == 202) {
        BOOL ok = pvz2_engine_set_wave_paused(sw.isOn);
        [self setStatus:ok ? (sw.isOn ? @"已暂停僵尸波次刷新" : @"已恢复僵尸波次刷新") : @"当前未处于正式战斗中" isError:!ok];
    } else if (sw.tag == 203) {
        pvz2_engine_set_tutorial_guard(sw.isOn);
        [self setStatus:sw.isOn ? @"新手教程防卡死护盾已开启（仅在强引导遮罩弹出时退避）" : @"已关闭教程护盾（全场景强制生效）" isError:NO];
    } else if (sw.tag == 204) {
        pvz2_engine_set_auto_kill_zombies(sw.isOn);
        [self setStatus:sw.isOn ? @"已开启自动全屏秒杀护航（进入对局自动清怪，免跳板生效）" : @"已关闭自动全屏秒杀护航" isError:NO];
    } else if (sw.tag == 205) {
        pvz2_engine_set_auto_plantfood_loop(sw.isOn);
        [self setStatus:sw.isOn ? @"已开启无限大招脉冲（对局内每2.4s全场植物放大招）" : @"已关闭无限大招脉冲" isError:NO];
    } else if (sw.tag == 806) {
        pvz2_engine_set_reset_account_on_new_game(sw.isOn);
        [self setStatus:sw.isOn ? @"已开启：新开局时一并清理旧账号本地缓存（旧槽位仍保留其原缓存）" : @"已关闭：新开局保留当前登录态仅清空本地存档文件" isError:NO];
    }
}

- (void)onToggleCheatFlag:(UISwitch *)sw {
    PvZ2CheatFlags flag = (PvZ2CheatFlags)sw.tag;
    pvz2_engine_set_cheat_flag(flag, sw.isOn);
    [self setStatus:sw.isOn ? @"已开启该强化开关（教程期自动退避）" : @"已关闭该强化开关" isError:NO];
}

- (void)onTogglePassSwitch:(UISwitch *)sw {
    if (sw.tag == 601) {
        BOOL ok = pvz2_engine_set_battle_order_privilege(sw.isOn);
        [self rebuildTabContent];
        [self setStatus:ok ? (sw.isOn ? @"已激活战令豪华特权（重进战令界面刷新）" : @"已关闭战令豪华特权") : @"战令管理器未初始化" isError:!ok];
    } else if (sw.tag == 602) {
        BOOL ok = pvz2_engine_set_pvp_pass_privilege(sw.isOn);
        [self rebuildTabContent];
        [self setStatus:ok ? (sw.isOn ? @"已激活 PVP 豪华通行证" : @"已关闭 PVP 豪华通行证") : @"PVP 通行证未初始化" isError:!ok];
    } else if (sw.tag == 603) {
        BOOL ok = pvz2_engine_set_privilege_bits(0x2u, sw.isOn);
        [self rebuildTabContent];
        [self setStatus:ok ? (sw.isOn ? @"月卡特权已激活并落盘" : @"月卡特权已取消") : @"未获取到存档" isError:!ok];
    } else if (sw.tag == 604) {
        BOOL ok = pvz2_engine_set_privilege_bits(0x0Fu, sw.isOn);
        [self rebuildTabContent];
        [self setStatus:ok ? (sw.isOn ? @"全特权卡 (0x0F) 已激活并落盘" : @"全特权卡已取消") : @"未获取到存档" isError:!ok];
    } else if (sw.tag == 605) {
        pvz2_engine_set_lock_max_passes(sw.isOn);
        [self rebuildTabContent];
        [self setStatus:sw.isOn ? @"已开启双通行证持续满级豪华锁定（打开战令界面直接领奖）" : @"已关闭双通行证持续锁定" isError:NO];
    }
}

- (void)onSpeedChanged:(UISegmentedControl *)seg {
    static const float kScales[] = {0.5f, 1.0f, 2.0f, 3.0f, 5.0f};
    NSInteger idx = seg.selectedSegmentIndex;
    if (idx < 0 || idx > 4) idx = 1;
    pvz2_engine_set_time_scale(kScales[idx]);
    [self setStatus:[NSString stringWithFormat:@"全局变速已切换为 %.1fx", kScales[idx]] isError:NO];
}

- (void)startPlantBatch:(PvZ2PlantBatchOp)op param:(int32_t)param label:(NSString *)label {
    __weak typeof(self) weakSelf = self;
    [self setStatus:[NSString stringWithFormat:@"开始平滑分帧%@...", label] isError:NO];
    pvz2_engine_run_plant_batch(op, param, ^(int32_t done, int32_t total) {
        __strong typeof(weakSelf) s = weakSelf;
        if (s) {
            [s setStatus:[NSString stringWithFormat:@"%@中 %d / %d（每40ms/2株防卡顿）", label, done, total] isError:NO];
        }
    }, ^(int32_t processed, BOOL ok) {
        __strong typeof(weakSelf) s = weakSelf;
        if (s) {
            if (s.selectedTab == 2) [s rebuildTabContent];
            [s setStatus:ok ? [NSString stringWithFormat:@"%@完成，共处理 %d 株植物并已落盘", label, processed] : @"批量操作已中止或未执行（请在大厅操作）" isError:!ok];
        }
    });
    if (self.selectedTab == 2) [self rebuildTabContent];
}

- (void)onTapAction:(UIButton *)btn {
    [self.overlayView endEditing:YES];
    NSInteger tag = btn.tag;

    // 多存档槽位动态按钮：2000+idx 切换，3000+idx 删除
    if (tag >= 2000 && tag < 3000) {
        NSUInteger idx = (NSUInteger)(tag - 2000);
        if (idx < self.cachedSlots.count) {
            NSDictionary *slot = self.cachedSlots[idx];
            NSString *slotId = slot[@"slotId"];
            NSString *slotName = slot[@"name"] ?: slotId;
            __weak typeof(self) weakSelf = self;
            [self showConfirmTitle:@"确认切换存档？"
                           message:[NSString stringWithFormat:@"将先自动保存你当前正在玩的进度，再切换至「%@」并立即安全退出应用。\n\n退出后重新点桌面图标打开游戏即可加载目标存档，绝不丢失旧进度。", slotName]
                       confirmText:@"保存并切换重启"
                      confirmColor:[UIColor colorWithRed:0.20 green:0.52 blue:0.88 alpha:1.0]
                         onConfirm:^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                NSString *msg = nil;
                BOOL ok = pvz2_engine_switch_to_slot(slotId, YES, &msg);
                [s setStatus:msg ?: (ok ? @"正在切换并重启..." : @"切换失败") isError:!ok];
            }];
        }
        return;
    }

    if (tag >= 3000 && tag < 4000) {
        NSUInteger idx = (NSUInteger)(tag - 3000);
        if (idx < self.cachedSlots.count) {
            NSDictionary *slot = self.cachedSlots[idx];
            NSString *slotId = slot[@"slotId"];
            NSString *slotName = slot[@"name"] ?: slotId;
            __weak typeof(self) weakSelf = self;
            [self showConfirmTitle:@"确认删除存档槽位？"
                           message:[NSString stringWithFormat:@"确定要永久删除槽位「%@」吗？此操作无法撤销。", slotName]
                       confirmText:@"确认删除"
                      confirmColor:[UIColor colorWithRed:0.78 green:0.22 blue:0.22 alpha:1.0]
                         onConfirm:^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                NSString *msg = nil;
                BOOL ok = pvz2_engine_delete_save_slot(slotId, &msg);
                [s rebuildTabContent];
                [s setStatus:msg ?: (ok ? @"已删除" : @"删除失败") isError:!ok];
            }];
        }
        return;
    }

    switch (tag) {
        // 战斗 & 沙盒 & 教程急救
        case 101: {
            int32_t val = (int32_t)[self.tfSun.text longLongValue];
            BOOL ok = pvz2_engine_set_sun(val);
            if (ok) self.tfSun.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_sun()];
            [self setStatus:ok ? @"局内阳光已更新" : @"当前未处于正式战斗中" isError:!ok];
            break;
        }
        case 102: {
            BOOL ok = pvz2_engine_add_sun(5000);
            if (ok) self.tfSun.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_sun()];
            [self setStatus:ok ? @"已增加 +5000 阳光" : @"当前未处于正式战斗中" isError:!ok];
            break;
        }
        case 103:
            [self setStatus:pvz2_engine_kill_all_zombies() ? @"已秒杀全屏僵尸" : @"当前未处于正式战斗中" isError:!pvz2_engine_in_board()];
            break;
        case 104:
            [self setStatus:pvz2_engine_plantfood_all_plants() ? @"已触发全场植物大招" : @"当前未处于正式战斗中" isError:!pvz2_engine_in_board()];
            break;
        case 105:
            [self setStatus:pvz2_engine_next_wave() ? @"已推进至下一波僵尸" : @"当前未处于正式战斗中" isError:!pvz2_engine_in_board()];
            break;
        case 106:
            [self setStatus:pvz2_engine_toggle_fps() ? @"已切换 FPS 性能显示" : @"当前未处于正式战斗中" isError:!pvz2_engine_in_board()];
            break;
        case 107:
            [self setStatus:pvz2_engine_spawn_random_plants() ? @"已随机铺满全场植物" : @"当前未处于正式战斗中" isError:!pvz2_engine_in_board()];
            break;
        case 108:
            [self setStatus:pvz2_engine_kill_all_plants() ? @"已清除全场植物" : @"当前未处于正式战斗中" isError:!pvz2_engine_in_board()];
            break;
        case 109:
            [self setStatus:pvz2_engine_remove_mowers() ? @"已移除全部小推车" : @"当前未处于正式战斗中" isError:!pvz2_engine_in_board()];
            break;
        case 110: {
            BOOL ok = pvz2_engine_finish_current_tutorial();
            [self rebuildTabContent];
            [self setStatus:ok ? @"已强制结束当前卡住的教程并落盘（如仍被遮罩请点右侧急救重启）" : @"未获取到存档" isError:!ok];
            break;
        }
        case 111: {
            BOOL ok = pvz2_engine_skip_all_main_tutorials();
            [self rebuildTabContent];
            [self setStatus:ok ? @"已标记主线教程全完成并落盘（点右侧急救重启可立刻生效）" : @"未获取到存档" isError:!ok];
            break;
        }
        case 112: {
            __weak typeof(self) weakSelf = self;
            [self showConfirmTitle:@"立即安全重启应用？"
                           message:@"将先尝试保存当前进度，随后干净退出应用（不触发异常回写）。重新点桌面图标进入即可脱困。"
                       confirmText:@"立即重启"
                      confirmColor:[UIColor colorWithRed:0.82 green:0.32 blue:0.20 alpha:1.0]
                         onConfirm:^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s setStatus:@"正在保存并安全重启..." isError:NO];
                pvz2_engine_save_profile();
                pvz2_engine_restart_app_cleanly();
            }];
            break;
        }

        // 安全强化一键开关
        case 301: {
            PvZ2CheatFlags rec = PvZ2CheatFlagFreePlanting |
                                 PvZ2CheatFlagUnlimitedPlantfood |
                                 PvZ2CheatFlagInvinciblePlants |
                                 PvZ2CheatFlagPlantfoodZombies |
                                 PvZ2CheatFlagSetPlantLevel5 |
                                 PvZ2CheatFlagHealthBars;
            pvz2_engine_set_all_cheat_flags(rec);
            [self rebuildTabContent];
            [self setStatus:@"已一键开启 6 项安全战斗强化（教程期自动退避）" isError:NO];
            break;
        }
        case 302:
            pvz2_engine_set_all_cheat_flags(PvZ2CheatFlagNone);
            [self rebuildTabContent];
            [self setStatus:@"已关闭全部强化开关" isError:NO];
            break;

        // 植物分帧永久养成
        case 701:
            [self startPlantBatch:PvZ2PlantBatchOpUnlockAll param:0 label:@"解锁全植物"];
            break;
        case 702:
            [self startPlantBatch:PvZ2PlantBatchOpMaxLevel5 param:5 label:@"全植物升5阶"];
            break;
        case 703:
            [self startPlantBatch:PvZ2PlantBatchOpMaxPieces param:9999 label:@"全植物9999碎片"];
            break;
        case 704:
            [self startPlantBatch:PvZ2PlantBatchOpMaxAvatarPieces param:9999 label:@"全装扮9999碎片"];
            break;
        case 705: {
            NSString *nm = [self.tfPlantName.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            BOOL ok = pvz2_engine_upgrade_single_plant(nm, 5, 0, 0);
            [self setStatus:ok ? [NSString stringWithFormat:@"已永久解锁并将 %@ 升至 5 阶", nm] : @"未找到该植物代号或档案未就绪" isError:!ok];
            break;
        }
        case 706: {
            NSString *nm = [self.tfPlantName.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            BOOL ok = pvz2_engine_upgrade_single_plant(nm, 0, 999, 999);
            [self setStatus:ok ? [NSString stringWithFormat:@"已为 %@ 设置 999 植物碎片与装扮碎片", nm] : @"未找到该植物代号" isError:!ok];
            break;
        }
        case 707: {
            NSString *nm = [self.tfPlantName.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            int32_t cnt = (int32_t)[self.tfPieceCount.text longLongValue];
            BOOL ok = pvz2_engine_upgrade_single_plant(nm, 0, cnt, 0);
            [self setStatus:ok ? [NSString stringWithFormat:@"已为 %@ 设置 %d 植物碎片", nm, cnt] : @"设置失败，请检查代号" isError:!ok];
            break;
        }
        case 708: {
            NSString *nm = [self.tfPlantName.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            int32_t cnt = (int32_t)[self.tfPieceCount.text longLongValue];
            BOOL ok = pvz2_engine_upgrade_single_plant(nm, 0, 0, cnt);
            [self setStatus:ok ? [NSString stringWithFormat:@"已为 %@ 设置 %d 装扮碎片", nm, cnt] : @"设置失败，请检查代号" isError:!ok];
            break;
        }
        case 709:
            pvz2_engine_cancel_plant_batch();
            [self setStatus:@"正在中止批量写入..." isError:NO];
            break;

        // 战令/通行证
        case 501: {
            int32_t lv = (int32_t)[self.tfBOLevel.text longLongValue];
            BOOL ok = pvz2_engine_set_battle_order_level(lv);
            [self rebuildTabContent];
            [self setStatus:ok ? [NSString stringWithFormat:@"战令等级已设为 Lv.%d", lv] : @"战令管理器未加载" isError:!ok];
            break;
        }
        case 502: {
            PvZ2PassStatus bo = pvz2_engine_get_battle_order_status();
            BOOL ok = bo.available && pvz2_engine_set_battle_order_level(bo.level + 50);
            [self rebuildTabContent];
            [self setStatus:ok ? @"战令等级已 +50 级" : @"战令管理器未加载" isError:!ok];
            break;
        }
        case 503: {
            BOOL ok = pvz2_engine_max_battle_order();
            [self rebuildTabContent];
            [self setStatus:ok ? @"常规战令已一键满级(100) + 豪华全开 + 秒杀0钻" : @"战令管理器未加载" isError:!ok];
            break;
        }
        case 504: {
            int32_t lv = (int32_t)[self.tfPVPLevel.text longLongValue];
            BOOL ok = pvz2_engine_set_pvp_pass_level(lv);
            [self rebuildTabContent];
            [self setStatus:ok ? [NSString stringWithFormat:@"PVP 通行证已设为 Lv.%d", lv] : @"PVP 通行证未加载" isError:!ok];
            break;
        }
        case 505: {
            BOOL ok = pvz2_engine_max_pvp_pass();
            [self rebuildTabContent];
            [self setStatus:ok ? @"PVP 赛季通行证已一键满级 + 豪华全开" : @"PVP 通行证未加载" isError:!ok];
            break;
        }

        // 资源、万能发奖
        case 401: {
            int32_t v = (int32_t)[self.tfCoins.text longLongValue];
            BOOL ok = pvz2_engine_set_coins(v);
            if (ok) self.tfCoins.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_coins()];
            [self setStatus:ok ? @"金币修改成功并已存档" : @"未获取到存档" isError:!ok];
            break;
        }
        case 402: {
            int32_t cur = pvz2_engine_get_coins();
            int32_t next = (cur > 998999999) ? 999999999 : (cur + 1000000);
            BOOL ok = pvz2_engine_set_coins(next);
            if (ok) self.tfCoins.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_coins()];
            [self setStatus:ok ? @"金币已 +100万 并存档" : @"未获取到存档" isError:!ok];
            break;
        }
        case 403: {
            int32_t v = (int32_t)[self.tfGems.text longLongValue];
            BOOL ok = pvz2_engine_set_gems(v);
            if (ok) self.tfGems.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_gems()];
            [self setStatus:ok ? @"总钻石修改成功并已存档" : @"未获取到存档" isError:!ok];
            break;
        }
        case 404: {
            int32_t cur = pvz2_engine_get_gems();
            int32_t next = (cur > 99899999) ? 99999999 : (cur + 100000);
            BOOL ok = pvz2_engine_set_gems(next);
            if (ok) self.tfGems.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_gems()];
            [self setStatus:ok ? @"总钻石已 +10万 并存档" : @"未获取到存档" isError:!ok];
            break;
        }
        case 405: {
            BOOL ok1 = pvz2_engine_set_coins(99999999);
            BOOL ok2 = pvz2_engine_set_gems(9999999);
            BOOL ok3 = pvz2_engine_set_recharge_gems(9999999);
            if (ok1) self.tfCoins.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_coins()];
            if (ok2) self.tfGems.text  = [NSString stringWithFormat:@"%d", pvz2_engine_get_gems()];
            if (ok3) self.tfRechargeGems.text = @"9999999";
            [self setStatus:(ok1 && ok2) ? @"金币/钻石/充值钻已全部拉满并存档" : @"未获取到存档" isError:!(ok1 && ok2)];
            break;
        }
        case 406:
            [self setStatus:pvz2_engine_save_profile() ? @"当前档案已立即写入本地存档" : @"未获取到存档" isError:!pvz2_engine_has_profile()];
            break;
        case 407:
            [self setStatus:pvz2_engine_unlock_all_levels() ? @"已解锁全部世界关卡并自动完成主线教程" : @"未获取到存档" isError:!pvz2_engine_has_profile()];
            break;
        case 408: {
            int32_t v = (int32_t)[self.tfRechargeGems.text longLongValue];
            BOOL ok = pvz2_engine_set_recharge_gems(v);
            if (ok) self.tfGems.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_gems()];
            [self setStatus:ok ? @"充值钻石已设置并存档" : @"未获取到存档" isError:!ok];
            break;
        }
        case 409: {
            BOOL ok = pvz2_engine_set_recharge_gems(9999999);
            if (ok) {
                self.tfRechargeGems.text = @"9999999";
                self.tfGems.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_gems()];
            }
            [self setStatus:ok ? @"充值钻石已拉满至 999万 并存档" : @"未获取到存档" isError:!ok];
            break;
        }
        case 410: {
            int32_t n = pvz2_engine_add_all_world_keys(99);
            [self setStatus:n > 0 ? [NSString stringWithFormat:@"已为 %d 个世界增加 +99 钥匙并存档", n] : @"未获取到存档" isError:(n == 0)];
            break;
        }
        case 411: {
            BOOL ok = pvz2_engine_add_stars(100);
            [self setStatus:ok ? @"已增加 +100 世界星星并存档" : @"未获取到存档" isError:!ok];
            break;
        }
        case 412: {
            int32_t n = pvz2_engine_unlock_all_powerups();
            [self setStatus:n > 0 ? @"已解锁全部辅助道具（金手指/黄瓜等）并存档" : @"未获取到存档" isError:(n == 0)];
            break;
        }
        case 413: {
            NSString *t = [self.tfRewardType.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSString *it = [self.tfRewardItem.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            int32_t cnt = (int32_t)[self.tfRewardCount.text longLongValue];
            BOOL ok = pvz2_engine_add_reward(t, it, cnt);
            [self setStatus:ok ? [NSString stringWithFormat:@"已发放 %@ (%@) x%d 并存档", t, it.length ? it : @"默认", cnt] : @"发奖失败，请检查类型与数量" isError:!ok];
            break;
        }
        case 416: {
            self.selectedTab = 5;
            self.tabControl.selectedSegmentIndex = 5;
            [self rebuildTabContent];
            break;
        }
        case 421:
            self.tfRewardType.text = @"coins"; self.tfRewardItem.text = @""; self.tfRewardCount.text = @"999999";
            [self setStatus:@"已填入金币预设，点下方「立即发放」即可到账" isError:NO];
            break;
        case 422:
            self.tfRewardType.text = @"gems"; self.tfRewardItem.text = @""; self.tfRewardCount.text = @"100000";
            [self setStatus:@"已填入钻石预设，点下方「立即发放」即可到账" isError:NO];
            break;
        case 423:
            self.tfRewardType.text = @"worldkey"; self.tfRewardItem.text = @""; self.tfRewardCount.text = @"99";
            [self setStatus:@"已填入通用世界钥匙预设，点下方「立即发放」即可到账" isError:NO];
            break;
        case 424:
            self.tfRewardType.text = @"sprout"; self.tfRewardItem.text = @""; self.tfRewardCount.text = @"99";
            [self setStatus:@"已填入禅境花园豆芽预设，点下方「立即发放」即可到账" isError:NO];
            break;

        // 多存档管理与一键新开局
        case 801: {
            NSString *customName = [self.tfNewSlotName.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSString *displayName = customName.length > 0 ? customName : @"自动编号新开局";
            __weak typeof(self) weakSelf = self;
            [self showConfirmTitle:@"确认开启全新存档（新开局）？"
                           message:[NSString stringWithFormat:@"1. 会先自动把你当前正在玩的进度完整保存回原存档槽位，旧存档绝不丢失。\n2. 创建全新空白槽位「%@」并清理当前进度与对局快照。\n3. 立即安全退出应用，重开游戏即进入全新开局，日后随时可在此页切回旧档。", displayName]
                       confirmText:@"保护旧档并新开局"
                      confirmColor:[UIColor colorWithRed:0.92 green:0.54 blue:0.12 alpha:1.0]
                         onConfirm:^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                NSString *msg = nil;
                BOOL ok = pvz2_engine_start_new_game_slot(customName, YES, &msg);
                [s setStatus:msg ?: (ok ? @"正在安全重启进入新开局..." : @"新开局创建失败") isError:!ok];
            }];
            break;
        }
        case 802: {
            NSString *customName = [self.tfNewSlotName.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSString *msg = nil;
            BOOL ok = pvz2_engine_create_snapshot_slot(customName, &msg);
            [self rebuildTabContent];
            [self setStatus:msg ?: (ok ? @"已另存新槽位" : @"另存失败") isError:!ok];
            break;
        }
        case 803: {
            NSString *msg = nil;
            BOOL ok = pvz2_engine_save_current_to_active_slot(&msg);
            [self rebuildTabContent];
            [self setStatus:msg ?: (ok ? @"同步成功" : @"同步失败") isError:!ok];
            break;
        }
        case 804: {
            [self rebuildTabContent];
            [self setStatus:@"存档槽位列表已刷新" isError:NO];
            break;
        }
        case 805: {
            NSString *newName = [self.tfNewSlotName.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSString *activeId = pvz2_engine_get_active_slot_id();
            NSString *msg = nil;
            BOOL ok = pvz2_engine_rename_save_slot(activeId ?: @"", newName, &msg);
            [self rebuildTabContent];
            [self setStatus:msg ?: (ok ? @"已重命名当前存档" : @"请在上方输入框填写新名称后再点改名") isError:!ok];
            break;
        }
        default:
            break;
    }
}

@end

__attribute__((constructor))
static void pvz2_mod_entry(void) {
    @autoreleasepool {
        // 第 1 步（最关键）：在 main() 与游戏读档之前，立即消费落地待切换/新开局事务
        pvz2_engine_apply_pending_save_switch_at_launch();

        // 第 2 步：若底包共存旧版 dylib，在其挂载后立即热接管清理，并在引擎就绪后挂载 v3.4 悬浮球
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.7 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [[PvZ2ModOverlayV34 shared] purgeLegacyOverlays];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [[PvZ2ModOverlayV34 shared] installWhenReady];
        });

        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification * _Nonnull note) {
            [[PvZ2ModOverlayV34 shared] purgeLegacyOverlays];
            if ([PvZ2ModOverlayV34 shared].installed) {
                [[PvZ2ModOverlayV34 shared] installWhenReady];
            }
        }];
    }
}
