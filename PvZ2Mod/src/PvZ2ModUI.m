//
// PvZ2ModUI.m
// 植物大战僵尸2 国服 v4.3.3 吸边悬浮球与三分页控制面板
//

#import "PvZ2ModEngine.h"
#import <UIKit/UIKit.h>

static UIWindow *pvz2_active_key_window(void) {
    UIApplication *app = [UIApplication sharedApplication];
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in app.connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive &&
                [scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                for (UIWindow *w in ws.windows) {
                    if (w.isKeyWindow && !w.hidden) return w;
                }
                for (UIWindow *w in ws.windows) {
                    if (!w.hidden && w.windowLevel == UIWindowLevelNormal) return w;
                }
            }
        }
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (app.keyWindow && !app.keyWindow.hidden) return app.keyWindow;
    for (UIWindow *w in app.windows) {
        if (!w.hidden) return w;
    }
#pragma clang diagnostic pop
    return nil;
}

@interface PvZ2ModOverlay : NSObject <UITextFieldDelegate>
@property (nonatomic, strong) UIButton *floatButton;
@property (nonatomic, strong) UIView *overlayView;
@property (nonatomic, strong) UISegmentedControl *tabControl;
@property (nonatomic, strong) UIStackView *contentStack;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) NSTimer *keepFrontTimer;
@property (nonatomic, assign) NSInteger selectedTab;

// 局内控件引用
@property (nonatomic, strong) UITextField *tfSun;
@property (nonatomic, strong) UISegmentedControl *speedControl;
// 货币控件引用
@property (nonatomic, strong) UITextField *tfCoins;
@property (nonatomic, strong) UITextField *tfGems;
@end

@implementation PvZ2ModOverlay

+ (instancetype)shared {
    static PvZ2ModOverlay *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[PvZ2ModOverlay alloc] init];
    });
    return inst;
}

- (void)installWhenReady {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *win = pvz2_active_key_window();
        if (!win || win.bounds.size.width < 120 || win.bounds.size.height < 120) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                [self installWhenReady];
            });
            return;
        }

        pvz2_engine_init();

        if (!self.floatButton) {
            BOOL isPad = ([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad);
            CGFloat sz = isPad ? 54.0 : 48.0;
            CGFloat startX = MAX(12.0, win.bounds.size.width - sz - 10.0);
            CGFloat startY = MAX(60.0, win.bounds.size.height * 0.35);

            UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
            btn.frame = CGRectMake(startX, startY, sz, sz);
            btn.layer.cornerRadius = sz * 0.5;
            btn.layer.borderWidth = 2.0;
            btn.layer.borderColor = [UIColor colorWithRed:0.35 green:0.90 blue:0.42 alpha:0.95].CGColor;
            btn.backgroundColor = [UIColor colorWithRed:0.08 green:0.14 blue:0.10 alpha:0.86];
            btn.layer.shadowColor = [UIColor blackColor].CGColor;
            btn.layer.shadowOpacity = 0.45;
            btn.layer.shadowOffset = CGSizeMake(0, 3);
            btn.layer.shadowRadius = 7;
            btn.alpha = 0.80;
            [btn setTitle:@"PvZ2" forState:UIControlStateNormal];
            [btn setTitleColor:[UIColor colorWithRed:1.0 green:0.88 blue:0.30 alpha:1.0] forState:UIControlStateNormal];
            btn.titleLabel.font = [UIFont boldSystemFontOfSize:isPad ? 14 : 13];
            [btn addTarget:self action:@selector(onTapFloatButton) forControlEvents:UIControlEventTouchUpInside];

            UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPanFloatButton:)];
            [btn addGestureRecognizer:pan];

            self.floatButton = btn;
        }

        if (self.floatButton.superview != win) {
            [self.floatButton removeFromSuperview];
            [win addSubview:self.floatButton];
        }
        [self clampFloatButtonInView:win snapToEdge:NO];
        [win bringSubviewToFront:self.floatButton];

        if (!self.keepFrontTimer) {
            self.keepFrontTimer = [NSTimer scheduledTimerWithTimeInterval:1.5
                                                                   target:self
                                                                 selector:@selector(ensureButtonOnTop)
                                                                 userInfo:nil
                                                                  repeats:YES];
        }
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

- (void)ensureButtonOnTop {
    UIWindow *win = pvz2_active_key_window();
    if (!win || !self.floatButton) return;
    if (self.floatButton.superview != win) {
        [win addSubview:self.floatButton];
    }
    [self clampFloatButtonInView:win snapToEdge:NO];
    if (self.overlayView && self.overlayView.superview == win) {
        [win bringSubviewToFront:self.overlayView];
    } else {
        [win bringSubviewToFront:self.floatButton];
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

#pragma mark - 面板构建

- (void)showPanel {
    UIWindow *win = pvz2_active_key_window();
    if (!win) return;

    UIView *overlay = [[UIView alloc] initWithFrame:win.bounds];
    overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    overlay.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.56];

    UITapGestureRecognizer *bgTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTapBackground:)];
    bgTap.cancelsTouchesInView = NO;
    [overlay addGestureRecognizer:bgTap];

    BOOL isPad = ([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad);
    CGFloat cardW = MIN(isPad ? 460.0 : 410.0, win.bounds.size.width - 28.0);
    CGFloat cardH = MIN(win.bounds.size.height - 24.0, isPad ? 520.0 : 350.0);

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

    // 顶部标题栏
    UIView *header = [[UIView alloc] init];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:header];

    UILabel *title = [[UILabel alloc] init];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"PvZ2 4.3.3 修改悬浮助手";
    title.font = [UIFont boldSystemFontOfSize:15.5];
    title.textColor = [UIColor colorWithRed:1.0 green:0.88 blue:0.30 alpha:1.0];
    [header addSubview:title];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [closeBtn setTitle:@"收起" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor colorWithWhite:0.86 alpha:1.0] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    [closeBtn addTarget:self action:@selector(dismissPanel) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:closeBtn];

    // 三分页切换条
    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"局内战斗", @"强化开关", @"货币存档"]];
    seg.translatesAutoresizingMaskIntoConstraints = NO;
    seg.selectedSegmentIndex = self.selectedTab;
    seg.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    if (@available(iOS 13.0, *)) {
        seg.selectedSegmentTintColor = [UIColor colorWithRed:0.20 green:0.66 blue:0.32 alpha:1.0];
    }
    [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:0.85 alpha:1.0],
                                  NSFontAttributeName: [UIFont boldSystemFontOfSize:12.5]}
                       forState:UIControlStateNormal];
    [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor],
                                  NSFontAttributeName: [UIFont boldSystemFontOfSize:12.5]}
                       forState:UIControlStateSelected];
    [seg addTarget:self action:@selector(onTabChanged:) forControlEvents:UIControlEventValueChanged];
    self.tabControl = seg;
    [card addSubview:seg];

    // 滚动内容区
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

    // 底部状态条
    UILabel *st = [[UILabel alloc] init];
    st.translatesAutoresizingMaskIntoConstraints = NO;
    st.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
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

        [seg.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:8],
        [seg.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [seg.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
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
    [win addSubview:overlay];
    [win bringSubviewToFront:overlay];

    [self rebuildTabContent];
}

- (void)dismissPanel {
    [self.overlayView endEditing:YES];
    [self.overlayView removeFromSuperview];
    self.overlayView = nil;
    self.contentStack = nil;
    self.tfSun = nil;
    self.tfCoins = nil;
    self.tfGems = nil;
}

- (void)onTapBackground:(UITapGestureRecognizer *)tap {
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
    [self rebuildTabContent];
}

- (void)setStatus:(NSString *)msg isError:(BOOL)isError {
    self.statusLabel.text = msg;
    self.statusLabel.textColor = isError
        ? [UIColor colorWithRed:1.0 green:0.55 blue:0.45 alpha:1.0]
        : [UIColor colorWithRed:0.55 green:0.94 blue:0.65 alpha:1.0];
}

#pragma mark - 通用组件构建

- (UIView *)buildInputRow:(NSString *)labelText
                fieldOut:(UITextField * __strong *)outTF
                    value:(NSString *)valText
                  btn1Txt:(NSString *)b1Txt
                  btn1Tag:(NSInteger)b1Tag
                  btn2Txt:(NSString *)b2Txt
                  btn2Tag:(NSInteger)b2Tag
                  enabled:(BOOL)enabled {
    UIView *row = [[UIView alloc] init];
    row.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = labelText;
    lbl.font = [UIFont boldSystemFontOfSize:13];
    lbl.textColor = enabled ? [UIColor whiteColor] : [UIColor colorWithWhite:0.55 alpha:1.0];
    [row addSubview:lbl];

    UITextField *tf = [[UITextField alloc] init];
    tf.translatesAutoresizingMaskIntoConstraints = NO;
    tf.backgroundColor = [UIColor colorWithWhite:1.0 alpha:enabled ? 0.12 : 0.05];
    tf.textColor = enabled ? [UIColor colorWithRed:1.0 green:0.92 blue:0.48 alpha:1.0] : [UIColor colorWithWhite:0.5 alpha:1.0];
    tf.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium];
    tf.layer.cornerRadius = 6;
    tf.keyboardType = UIKeyboardTypeNumberPad;
    tf.textAlignment = NSTextAlignmentRight;
    tf.rightView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 1)];
    tf.rightViewMode = UITextFieldViewModeAlways;
    tf.text = valText;
    tf.enabled = enabled;
    tf.delegate = self;
    [row addSubview:tf];
    if (outTF) *outTF = tf;

    UIButton *b1 = [self makeMiniButton:b1Txt tag:b1Tag bg:[UIColor colorWithRed:0.20 green:0.64 blue:0.34 alpha:1.0] fg:[UIColor whiteColor] enabled:enabled];
    UIButton *b2 = [self makeMiniButton:b2Txt tag:b2Tag bg:[UIColor colorWithRed:1.0 green:0.82 blue:0.24 alpha:1.0] fg:[UIColor colorWithRed:0.10 green:0.12 blue:0.14 alpha:1.0] enabled:enabled];
    [row addSubview:b1];
    [row addSubview:b2];

    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintEqualToConstant:34],
        [lbl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [lbl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [lbl.widthAnchor constraintEqualToConstant:64],

        [b2.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [b2.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [b2.widthAnchor constraintEqualToConstant:58],
        [b2.heightAnchor constraintEqualToConstant:28],

        [b1.trailingAnchor constraintEqualToAnchor:b2.leadingAnchor constant:-6],
        [b1.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [b1.widthAnchor constraintEqualToConstant:58],
        [b1.heightAnchor constraintEqualToConstant:28],

        [tf.leadingAnchor constraintEqualToAnchor:lbl.trailingAnchor constant:6],
        [tf.trailingAnchor constraintEqualToAnchor:b1.leadingAnchor constant:-6],
        [tf.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [tf.heightAnchor constraintEqualToConstant:28],
    ]];
    return row;
}

- (UIButton *)makeMiniButton:(NSString *)title tag:(NSInteger)tag bg:(UIColor *)bg fg:(UIColor *)fg enabled:(BOOL)enabled {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:enabled ? fg : [UIColor colorWithWhite:0.65 alpha:1.0] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    btn.backgroundColor = enabled ? bg : [UIColor colorWithWhite:0.28 alpha:1.0];
    btn.layer.cornerRadius = 6;
    btn.tag = tag;
    btn.enabled = enabled;
    [btn addTarget:self action:@selector(onTapAction:) forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (UIButton *)makeWideButton:(NSString *)title tag:(NSInteger)tag bg:(UIColor *)bg fg:(UIColor *)fg enabled:(BOOL)enabled {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:enabled ? fg : [UIColor colorWithWhite:0.65 alpha:1.0] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
    btn.backgroundColor = enabled ? bg : [UIColor colorWithWhite:0.25 alpha:1.0];
    btn.layer.cornerRadius = 8;
    btn.tag = tag;
    btn.enabled = enabled;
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
    lbl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    lbl.textColor = enabled ? [UIColor colorWithWhite:0.93 alpha:1.0] : [UIColor colorWithWhite:0.52 alpha:1.0];
    [row addSubview:lbl];

    UISwitch *sw = [[UISwitch alloc] init];
    sw.translatesAutoresizingMaskIntoConstraints = NO;
    sw.on = isOn;
    sw.enabled = enabled;
    sw.tag = tag;
    sw.onTintColor = [UIColor colorWithRed:0.24 green:0.78 blue:0.42 alpha:1.0];
    sw.transform = CGAffineTransformMakeScale(0.82, 0.82);
    [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [row addSubview:sw];

    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintEqualToConstant:30],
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

#pragma mark - 三分页内容渲染

- (void)rebuildTabContent {
    for (UIView *v in [self.contentStack.arrangedSubviews copy]) {
        [self.contentStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }

    if (self.selectedTab == 0) {
        [self buildBattleTab];
    } else if (self.selectedTab == 1) {
        [self buildCheatTab];
    } else {
        [self buildCurrencyTab];
    }
}

- (void)buildBattleTab {
    BOOL inBoard = pvz2_engine_in_board();
    int32_t curSun = inBoard ? pvz2_engine_get_sun() : 0;

    [self.contentStack addArrangedSubview:[self buildInputRow:@"局内阳光"
                                                     fieldOut:&_tfSun
                                                        value:inBoard ? [NSString stringWithFormat:@"%d", curSun] : @"未进关卡"
                                                      btn1Txt:@"设置"
                                                      btn1Tag:101
                                                      btn2Txt:@"+5000"
                                                      btn2Tag:102
                                                      enabled:inBoard]];

    [self.contentStack addArrangedSubview:[self buildSwitchRow:@"锁定无限阳光"
                                                      subtitle:@"自动维持 9900"
                                                          isOn:pvz2_engine_get_lock_sun()
                                                           tag:201
                                                        action:@selector(onToggleBattleSwitch:)
                                                       enabled:YES]];

    [self.contentStack addArrangedSubview:[self buildSwitchRow:@"暂停僵尸刷波"
                                                      subtitle:@"停止刷新新波次"
                                                          isOn:inBoard ? pvz2_engine_get_wave_paused() : NO
                                                           tag:202
                                                        action:@selector(onToggleBattleSwitch:)
                                                       enabled:inBoard]];

    // 全局变速栏
    UIView *speedWrap = [[UIView alloc] init];
    speedWrap.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *sLbl = [[UILabel alloc] init];
    sLbl.translatesAutoresizingMaskIntoConstraints = NO;
    sLbl.text = @"全局变速";
    sLbl.font = [UIFont boldSystemFontOfSize:13];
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
                                  NSFontAttributeName: [UIFont boldSystemFontOfSize:12]}
                       forState:UIControlStateNormal];
    [spd addTarget:self action:@selector(onSpeedChanged:) forControlEvents:UIControlEventValueChanged];
    self.speedControl = spd;
    [speedWrap addSubview:spd];

    [NSLayoutConstraint activateConstraints:@[
        [speedWrap.heightAnchor constraintEqualToConstant:32],
        [sLbl.leadingAnchor constraintEqualToAnchor:speedWrap.leadingAnchor],
        [sLbl.centerYAnchor constraintEqualToAnchor:speedWrap.centerYAnchor],
        [sLbl.widthAnchor constraintEqualToConstant:64],
        [spd.leadingAnchor constraintEqualToAnchor:sLbl.trailingAnchor constant:6],
        [spd.trailingAnchor constraintEqualToAnchor:speedWrap.trailingAnchor],
        [spd.centerYAnchor constraintEqualToAnchor:speedWrap.centerYAnchor],
        [spd.heightAnchor constraintEqualToConstant:28],
    ]];
    [self.contentStack addArrangedSubview:speedWrap];

    // 核心战斗快捷按钮
    UIButton *bKill = [self makeWideButton:@"一键清屏秒杀僵尸" tag:103 bg:[UIColor colorWithRed:0.85 green:0.25 blue:0.25 alpha:1.0] fg:[UIColor whiteColor] enabled:inBoard];
    UIButton *bPF   = [self makeWideButton:@"全场植物集体大招" tag:104 bg:[UIColor colorWithRed:0.18 green:0.66 blue:0.38 alpha:1.0] fg:[UIColor whiteColor] enabled:inBoard];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bKill right:bPF]];

    UIButton *bWave = [self makeWideButton:@"立即触发下一波" tag:105 bg:[UIColor colorWithRed:0.20 green:0.48 blue:0.86 alpha:1.0] fg:[UIColor whiteColor] enabled:inBoard];
    UIButton *bFPS  = [self makeWideButton:@"切换 FPS 性能浮标" tag:106 bg:[UIColor colorWithRed:0.32 green:0.36 blue:0.44 alpha:1.0] fg:[UIColor whiteColor] enabled:inBoard];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bWave right:bFPS]];

    [self setStatus:inBoard ? @"已检测到关卡对局，局内功能全部可用" : @"当前处于大厅/地图，进入关卡后即可使用局内战斗功能" isError:NO];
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
        banner.text = @"内置强化引擎桥接：已激活（即时生效，自动保存）";
        banner.backgroundColor = [UIColor colorWithRed:0.14 green:0.45 blue:0.24 alpha:0.65];
        banner.textColor = [UIColor colorWithRed:0.70 green:1.0 blue:0.78 alpha:1.0];
    } else {
        banner.text = @"内置桥接未激活：请使用 inject_pvz2_ipa.py 注入版 IPA";
        banner.backgroundColor = [UIColor colorWithRed:0.55 green:0.24 blue:0.14 alpha:0.65];
        banner.textColor = [UIColor colorWithRed:1.0 green:0.84 blue:0.72 alpha:1.0];
    }
    [self.contentStack addArrangedSubview:banner];

    struct {
        const char *title;
        const char *sub;
        PvZ2CheatFlags flag;
    } items[] = {
        {"0阳光 + 无冷却种植",  "FreePlanting",       PvZ2CheatFlagFreePlanting},
        {"无限能量豆",          "UnlimitedPlantfood", PvZ2CheatFlagUnlimitedPlantfood},
        {"植物无敌",            "InvinciblePlants",   PvZ2CheatFlagInvinciblePlants},
        {"全僵尸必掉能量豆",    "PlantfoodZombies",   PvZ2CheatFlagPlantfoodZombies},
        {"全植物临时 5 阶",     "SetPlantLevel5",     PvZ2CheatFlagSetPlantLevel5},
        {"全植物装扮生效",      "SetPlantAvatar",     PvZ2CheatFlagSetPlantAvatar},
        {"冻结关卡计时器",      "FreezeBoardTimer",   PvZ2CheatFlagFreezeBoardTimer},
        {"显示全屏血条",        "HealthBars",         PvZ2CheatFlagHealthBars},
        {"屏蔽干扰弹窗",        "PopUpDisabled",      PvZ2CheatFlagPopUpDisabled},
    };

    for (size_t i = 0; i < sizeof(items)/sizeof(items[0]); i++) {
        BOOL on = (flags & items[i].flag) != 0;
        [self.contentStack addArrangedSubview:[self buildSwitchRow:[NSString stringWithUTF8String:items[i].title]
                                                          subtitle:[NSString stringWithUTF8String:items[i].sub]
                                                              isOn:on
                                                               tag:(NSInteger)items[i].flag
                                                            action:@selector(onToggleCheatFlag:)
                                                           enabled:bridgeOK]];
    }

    UIButton *bAllOn  = [self makeWideButton:@"推荐强化一键全开" tag:301 bg:[UIColor colorWithRed:0.18 green:0.66 blue:0.38 alpha:1.0] fg:[UIColor whiteColor] enabled:bridgeOK];
    UIButton *bAllOff = [self makeWideButton:@"全部关闭" tag:302 bg:[UIColor colorWithRed:0.38 green:0.38 blue:0.42 alpha:1.0] fg:[UIColor whiteColor] enabled:bridgeOK];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bAllOn right:bAllOff]];

    [self setStatus:bridgeOK ? @"开关实时驱动 PvZ2 原生引擎，重进游戏自动记忆" : @"当前为纯 dylib 模式，局内战斗与货币修改仍可正常使用" isError:!bridgeOK];
}

- (void)buildCurrencyTab {
    BOOL hasProf = pvz2_engine_has_profile();
    int32_t coins = hasProf ? pvz2_engine_get_coins() : 0;
    int32_t gems  = hasProf ? pvz2_engine_get_gems()  : 0;

    [self.contentStack addArrangedSubview:[self buildInputRow:@"金币"
                                                     fieldOut:&_tfCoins
                                                        value:hasProf ? [NSString stringWithFormat:@"%d", coins] : @"等待存档"
                                                      btn1Txt:@"设置"
                                                      btn1Tag:401
                                                      btn2Txt:@"+100万"
                                                      btn2Tag:402
                                                      enabled:hasProf]];

    [self.contentStack addArrangedSubview:[self buildInputRow:@"钻石"
                                                     fieldOut:&_tfGems
                                                        value:hasProf ? [NSString stringWithFormat:@"%d", gems] : @"等待存档"
                                                      btn1Txt:@"设置"
                                                      btn1Tag:403
                                                      btn2Txt:@"+10万"
                                                      btn2Tag:404
                                                      enabled:hasProf]];

    UIButton *bMax  = [self makeWideButton:@"金币/钻石一键全满" tag:405 bg:[UIColor colorWithRed:1.0 green:0.80 blue:0.22 alpha:1.0] fg:[UIColor colorWithRed:0.10 green:0.12 blue:0.14 alpha:1.0] enabled:hasProf];
    UIButton *bSave = [self makeWideButton:@"立即写入本地存档" tag:406 bg:[UIColor colorWithRed:0.20 green:0.52 blue:0.88 alpha:1.0] fg:[UIColor whiteColor] enabled:hasProf];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bMax right:bSave]];

    UIButton *bUnlock = [self makeWideButton:@"一键解锁全部世界关卡" tag:407 bg:[UIColor colorWithRed:0.18 green:0.68 blue:0.42 alpha:1.0] fg:[UIColor whiteColor] enabled:hasProf];
    [bUnlock.heightAnchor constraintEqualToConstant:36].active = YES;
    [self.contentStack addArrangedSubview:bUnlock];

    [self setStatus:hasProf ? @"已读取当前存档，修改后自动加密落盘" : @"请进入游戏主界面完成存档加载后再修改" isError:!hasProf];
}

#pragma mark - 交互事件

- (void)onToggleBattleSwitch:(UISwitch *)sw {
    if (sw.tag == 201) {
        pvz2_engine_set_lock_sun(sw.isOn);
        if (pvz2_engine_in_board() && self.tfSun) {
            self.tfSun.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_sun()];
        }
        [self setStatus:sw.isOn ? @"已开启无限阳光自动维持 (9900)" : @"已关闭阳光锁定" isError:NO];
    } else if (sw.tag == 202) {
        BOOL ok = pvz2_engine_set_wave_paused(sw.isOn);
        [self setStatus:ok ? (sw.isOn ? @"已暂停僵尸波次刷新" : @"已恢复僵尸波次刷新") : @"当前未进入关卡" isError:!ok];
    }
}

- (void)onToggleCheatFlag:(UISwitch *)sw {
    PvZ2CheatFlags flag = (PvZ2CheatFlags)sw.tag;
    pvz2_engine_set_cheat_flag(flag, sw.isOn);
    [self setStatus:sw.isOn ? @"已开启该强化开关（实时生效）" : @"已关闭该强化开关" isError:NO];
}

- (void)onSpeedChanged:(UISegmentedControl *)seg {
    static const float kScales[] = {0.5f, 1.0f, 2.0f, 3.0f, 5.0f};
    NSInteger idx = seg.selectedSegmentIndex;
    if (idx < 0 || idx > 4) idx = 1;
    pvz2_engine_set_time_scale(kScales[idx]);
    [self setStatus:[NSString stringWithFormat:@"全局变速已切换为 %.1fx", kScales[idx]] isError:NO];
}

- (void)onTapAction:(UIButton *)btn {
    [self.overlayView endEditing:YES];
    switch (btn.tag) {
        case 101: { // 设置阳光
            int32_t val = (int32_t)[self.tfSun.text longLongValue];
            BOOL ok = pvz2_engine_set_sun(val);
            if (ok) self.tfSun.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_sun()];
            [self setStatus:ok ? @"局内阳光已更新" : @"当前未进入关卡" isError:!ok];
            break;
        }
        case 102: { // +5000 阳光
            BOOL ok = pvz2_engine_add_sun(5000);
            if (ok) self.tfSun.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_sun()];
            [self setStatus:ok ? @"已增加 +5000 阳光" : @"当前未进入关卡" isError:!ok];
            break;
        }
        case 103: { // 一键清屏
            BOOL ok = pvz2_engine_kill_all_zombies();
            [self setStatus:ok ? @"已执行一键清屏秒杀全部僵尸" : @"当前未进入关卡" isError:!ok];
            break;
        }
        case 104: { // 全场大招
            BOOL ok = pvz2_engine_plantfood_all_plants();
            [self setStatus:ok ? @"已触发全场植物能量豆大招" : @"当前未进入关卡" isError:!ok];
            break;
        }
        case 105: { // 立即下一波
            BOOL ok = pvz2_engine_next_wave();
            [self setStatus:ok ? @"已推进至下一波僵尸" : @"当前未进入关卡" isError:!ok];
            break;
        }
        case 106: { // FPS 浮标
            BOOL ok = pvz2_engine_toggle_fps();
            [self setStatus:ok ? @"已切换 FPS 性能显示" : @"当前未进入关卡" isError:!ok];
            break;
        }
        case 301: { // 强化一键全开（推荐组合）
            PvZ2CheatFlags rec = PvZ2CheatFlagFreePlanting |
                                 PvZ2CheatFlagUnlimitedPlantfood |
                                 PvZ2CheatFlagInvinciblePlants |
                                 PvZ2CheatFlagPlantfoodZombies |
                                 PvZ2CheatFlagSetPlantLevel5 |
                                 PvZ2CheatFlagHealthBars;
            pvz2_engine_set_all_cheat_flags(rec);
            [self rebuildTabContent];
            [self setStatus:@"已一键开启推荐战斗强化组合" isError:NO];
            break;
        }
        case 302: { // 强化全关
            pvz2_engine_set_all_cheat_flags(PvZ2CheatFlagNone);
            [self rebuildTabContent];
            [self setStatus:@"已关闭全部强化开关" isError:NO];
            break;
        }
        case 401: { // 设置金币
            int32_t v = (int32_t)[self.tfCoins.text longLongValue];
            BOOL ok = pvz2_engine_set_coins(v);
            if (ok) self.tfCoins.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_coins()];
            [self setStatus:ok ? @"金币修改成功并已存档" : @"未获取到存档" isError:!ok];
            break;
        }
        case 402: { // +100万金币
            int32_t cur = pvz2_engine_get_coins();
            int32_t next = (cur > 998999999) ? 999999999 : (cur + 1000000);
            BOOL ok = pvz2_engine_set_coins(next);
            if (ok) self.tfCoins.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_coins()];
            [self setStatus:ok ? @"金币已 +100万 并存档" : @"未获取到存档" isError:!ok];
            break;
        }
        case 403: { // 设置钻石
            int32_t v = (int32_t)[self.tfGems.text longLongValue];
            BOOL ok = pvz2_engine_set_gems(v);
            if (ok) self.tfGems.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_gems()];
            [self setStatus:ok ? @"钻石修改成功并已存档" : @"未获取到存档" isError:!ok];
            break;
        }
        case 404: { // +10万钻石
            int32_t cur = pvz2_engine_get_gems();
            int32_t next = (cur > 99899999) ? 99999999 : (cur + 100000);
            BOOL ok = pvz2_engine_set_gems(next);
            if (ok) self.tfGems.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_gems()];
            [self setStatus:ok ? @"钻石已 +10万 并存档" : @"未获取到存档" isError:!ok];
            break;
        }
        case 405: { // 一键双满
            BOOL ok1 = pvz2_engine_set_coins(99999999);
            BOOL ok2 = pvz2_engine_set_gems(9999999);
            if (ok1) self.tfCoins.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_coins()];
            if (ok2) self.tfGems.text  = [NSString stringWithFormat:@"%d", pvz2_engine_get_gems()];
            [self setStatus:(ok1 && ok2) ? @"金币(9999万)与钻石(999万)已双满并存档" : @"未获取到存档" isError:!(ok1 && ok2)];
            break;
        }
        case 406: { // 立即存档
            BOOL ok = pvz2_engine_save_profile();
            [self setStatus:ok ? @"当前档案已立即写入本地存档" : @"未获取到存档" isError:!ok];
            break;
        }
        case 407: { // 一键解锁全关卡
            BOOL ok = pvz2_engine_unlock_all_levels();
            [self setStatus:ok ? @"已执行全部世界关卡解锁并存档（重进地图刷新）" : @"未获取到存档" isError:!ok];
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
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification * _Nonnull note) {
            [[PvZ2ModOverlay shared] installWhenReady];
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [[PvZ2ModOverlay shared] installWhenReady];
        });
    }
}
