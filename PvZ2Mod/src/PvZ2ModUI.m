//
// PvZ2ModUI.m
// 植物大战僵尸2 国服 v4.3.3 吸边悬浮球与四分页全家桶控制面板 v2.0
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
// 通行证控件引用
@property (nonatomic, strong) UITextField *tfBOLevel;
@property (nonatomic, strong) UITextField *tfPVPLevel;
// 货币控件引用
@property (nonatomic, strong) UITextField *tfCoins;
@property (nonatomic, strong) UITextField *tfGems;
@property (nonatomic, strong) UITextField *tfRechargeGems;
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
    CGFloat cardW = MIN(isPad ? 480.0 : 426.0, win.bounds.size.width - 24.0);
    CGFloat cardH = MIN(win.bounds.size.height - 22.0, isPad ? 560.0 : 356.0);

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
    title.text = @"PvZ2 4.3.3 全家桶悬浮助手 v2.0";
    title.font = [UIFont boldSystemFontOfSize:15.0];
    title.textColor = [UIColor colorWithRed:1.0 green:0.88 blue:0.30 alpha:1.0];
    [header addSubview:title];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [closeBtn setTitle:@"收起" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor colorWithWhite:0.86 alpha:1.0] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    [closeBtn addTarget:self action:@selector(dismissPanel) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:closeBtn];

    // 四分页切换条
    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"局内战斗", @"强化开关", @"通行证/特权", @"货币存档"]];
    seg.translatesAutoresizingMaskIntoConstraints = NO;
    seg.selectedSegmentIndex = self.selectedTab;
    seg.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    if (@available(iOS 13.0, *)) {
        seg.selectedSegmentTintColor = [UIColor colorWithRed:0.20 green:0.66 blue:0.32 alpha:1.0];
    }
    [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:0.85 alpha:1.0],
                                  NSFontAttributeName: [UIFont boldSystemFontOfSize:11.5]}
                       forState:UIControlStateNormal];
    [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor],
                                  NSFontAttributeName: [UIFont boldSystemFontOfSize:11.5]}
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
    self.tfBOLevel = nil;
    self.tfPVPLevel = nil;
    self.tfCoins = nil;
    self.tfGems = nil;
    self.tfRechargeGems = nil;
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

- (void)setStatus:(NSString *)text isError:(BOOL)isError {
    if (!self.statusLabel) return;
    self.statusLabel.text = text;
    self.statusLabel.textColor = isError
        ? [UIColor colorWithRed:1.0 green:0.55 blue:0.45 alpha:1.0]
        : [UIColor colorWithRed:0.55 green:0.94 blue:0.65 alpha:1.0];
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

- (UIView *)buildInputRow:(NSString *)labelText
                 fieldOut:(UITextField * __strong *)fieldOut
                    value:(NSString *)val
                  btn1Txt:(NSString *)btn1Txt
                  btn1Tag:(NSInteger)btn1Tag
                  btn2Txt:(NSString *)btn2Txt
                  btn2Tag:(NSInteger)btn2Tag
                  enabled:(BOOL)enabled {
    UIView *row = [[UIView alloc] init];
    row.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = labelText;
    lbl.font = [UIFont boldSystemFontOfSize:12.5];
    lbl.textColor = [UIColor whiteColor];
    [row addSubview:lbl];

    UITextField *tf = [[UITextField alloc] init];
    tf.translatesAutoresizingMaskIntoConstraints = NO;
    tf.text = val;
    tf.enabled = enabled;
    tf.keyboardType = UIKeyboardTypeNumberPad;
    tf.returnKeyType = UIReturnKeyDone;
    tf.delegate = self;
    tf.font = [UIFont monospacedDigitSystemFontOfSize:12.5 weight:UIFontWeightSemibold];
    tf.textColor = enabled ? [UIColor whiteColor] : [UIColor colorWithWhite:0.55 alpha:1.0];
    tf.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    tf.layer.cornerRadius = 6;
    tf.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 1)];
    tf.leftViewMode = UITextFieldViewModeAlways;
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
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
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
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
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

#pragma mark - 四分页内容渲染

- (void)rebuildTabContent {
    for (UIView *v in [self.contentStack.arrangedSubviews copy]) {
        [self.contentStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }

    if (self.selectedTab == 0) {
        [self buildBattleTab];
    } else if (self.selectedTab == 1) {
        [self buildCheatTab];
    } else if (self.selectedTab == 2) {
        [self buildPassTab];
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
    sLbl.font = [UIFont boldSystemFontOfSize:12.5];
    sLbl.textColor = [UIColor whiteColor];
    [speedWrap addSubview:sLbl];

    UISegmentedControl *spd = [[UISegmentedControl alloc] initWithItems:@[@"0.5x", @"1x", @"2x", @"3x", @"5x", @"8x"]];
    spd.translatesAutoresizingMaskIntoConstraints = NO;
    float curScale = pvz2_engine_get_time_scale();
    NSInteger idx = 1;
    if (curScale < 0.75f) idx = 0;
    else if (curScale < 1.5f) idx = 1;
    else if (curScale < 2.5f) idx = 2;
    else if (curScale < 4.0f) idx = 3;
    else if (curScale < 6.5f) idx = 4;
    else idx = 5;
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
        banner.text = @"内置强化引擎桥接：已激活（22 项原生开关即时生效）";
        banner.backgroundColor = [UIColor colorWithRed:0.14 green:0.45 blue:0.24 alpha:0.65];
        banner.textColor = [UIColor colorWithRed:0.70 green:1.0 blue:0.78 alpha:1.0];
    } else {
        banner.text = @"内置桥接未激活：请使用 inject_pvz2_ipa.py 注入版 IPA";
        banner.backgroundColor = [UIColor colorWithRed:0.55 green:0.24 blue:0.14 alpha:0.65];
        banner.textColor = [UIColor colorWithRed:1.0 green:0.84 blue:0.72 alpha:1.0];
    }
    [self.contentStack addArrangedSubview:banner];

    UIButton *bAllOn  = [self makeWideButton:@"推荐战斗一键全开" tag:301 bg:[UIColor colorWithRed:0.18 green:0.66 blue:0.38 alpha:1.0] fg:[UIColor whiteColor] enabled:bridgeOK];
    UIButton *bAllOff = [self makeWideButton:@"全部关闭" tag:302 bg:[UIColor colorWithRed:0.38 green:0.38 blue:0.42 alpha:1.0] fg:[UIColor whiteColor] enabled:bridgeOK];
    [self.contentStack addArrangedSubview:[self makeButtonPair:bAllOn right:bAllOff]];

    [self.contentStack addArrangedSubview:[self makeSectionHeader:@"核心战斗强化"]];

    struct {
        const char *title;
        const char *sub;
        PvZ2CheatFlags flag;
    } combatItems[] = {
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
        BOOL on = (flags & combatItems[i].flag) != 0;
        [self.contentStack addArrangedSubview:[self buildSwitchRow:[NSString stringWithUTF8String:combatItems[i].title]
                                                          subtitle:[NSString stringWithUTF8String:combatItems[i].sub]
                                                              isOn:on
                                                               tag:(NSInteger)combatItems[i].flag
                                                            action:@selector(onToggleCheatFlag:)
                                                           enabled:bridgeOK]];
    }

    [self.contentStack addArrangedSubview:[self makeSectionHeader:@"玩法与世界地图全家桶"]];

    struct {
        const char *title;
        const char *sub;
        PvZ2CheatFlags flag;
    } extraItems[] = {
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
        {"屏蔽干扰弹窗",        "PopUpDisabled",          PvZ2CheatFlagPopUpDisabled},
        {"官方隐藏左侧调试栏",  "LeftSideCheatUI",        PvZ2CheatFlagLeftSideCheatUI},
    };
    for (size_t i = 0; i < sizeof(extraItems)/sizeof(extraItems[0]); i++) {
        BOOL on = (flags & extraItems[i].flag) != 0;
        [self.contentStack addArrangedSubview:[self buildSwitchRow:[NSString stringWithUTF8String:extraItems[i].title]
                                                          subtitle:[NSString stringWithUTF8String:extraItems[i].sub]
                                                              isOn:on
                                                               tag:(NSInteger)extraItems[i].flag
                                                            action:@selector(onToggleCheatFlag:)
                                                           enabled:bridgeOK]];
    }

    [self setStatus:bridgeOK ? @"开关实时驱动 PvZ2 原生引擎，重进游戏自动记忆" : @"当前为纯 dylib 模式，局内战斗/通行证/货币修改仍可用" isError:!bridgeOK];
}

- (void)buildPassTab {
    PvZ2PassStatus bo = pvz2_engine_get_battle_order_status();
    PvZ2PassStatus pvp = pvz2_engine_get_pvp_pass_status();
    BOOL hasProf = pvz2_engine_has_profile();
    uint32_t privMask = hasProf ? pvz2_engine_get_privilege_mask() : 0;

    // 1. 常规战令 / 通行证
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

    // 2. PVP 赛季通行证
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
                                                      enabled:pvp.available]];

    [self.contentStack addArrangedSubview:[self buildSwitchRow:@"PVP 豪华通行证特权"
                                                      subtitle:@"NewPVPBattlePassData"
                                                          isOn:(pvp.available && pvp.isPrivilege != 0)
                                                           tag:602
                                                        action:@selector(onTogglePassSwitch:)
                                                       enabled:pvp.available]];

    // 3. 月卡与全特权卡
    [self.contentStack addArrangedSubview:[self makeSectionHeader:[NSString stringWithFormat:@"月卡与特权卡 (Mask: 0x%X)", privMask]]];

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

    [self setStatus:@"修改战令/通行证后重新点开对应界面即可刷新显示与领奖" isError:NO];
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

    [self.contentStack addArrangedSubview:[self buildInputRow:@"总钻石"
                                                     fieldOut:&_tfGems
                                                        value:hasProf ? [NSString stringWithFormat:@"%d", gems] : @"等待存档"
                                                      btn1Txt:@"设置"
                                                      btn1Tag:403
                                                      btn2Txt:@"+10万"
                                                      btn2Tag:404
                                                      enabled:hasProf]];

    [self.contentStack addArrangedSubview:[self buildInputRow:@"充值钻石"
                                                     fieldOut:&_tfRechargeGems
                                                        value:hasProf ? @"999999" : @"等待存档"
                                                      btn1Txt:@"设置"
                                                      btn1Tag:408
                                                      btn2Txt:@"拉满"
                                                      btn2Tag:409
                                                      enabled:hasProf]];

    UIButton *bMax  = [self makeWideButton:@"金币/钻石/充值钻一键全满" tag:405 bg:[UIColor colorWithRed:1.0 green:0.80 blue:0.22 alpha:1.0] fg:[UIColor colorWithRed:0.10 green:0.12 blue:0.14 alpha:1.0] enabled:hasProf];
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
    }
}

- (void)onSpeedChanged:(UISegmentedControl *)seg {
    static const float kScales[] = {0.5f, 1.0f, 2.0f, 3.0f, 5.0f, 8.0f};
    NSInteger idx = seg.selectedSegmentIndex;
    if (idx < 0 || idx > 5) idx = 1;
    pvz2_engine_set_time_scale(kScales[idx]);
    [self setStatus:[NSString stringWithFormat:@"全局变速已切换为 %.1fx", kScales[idx]] isError:NO];
}

- (void)onTapAction:(UIButton *)btn {
    [self.overlayView endEditing:YES];
    switch (btn.tag) {
        case 101: {
            int32_t val = (int32_t)[self.tfSun.text longLongValue];
            BOOL ok = pvz2_engine_set_sun(val);
            if (ok) self.tfSun.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_sun()];
            [self setStatus:ok ? @"局内阳光已更新" : @"当前未进入关卡" isError:!ok];
            break;
        }
        case 102: {
            BOOL ok = pvz2_engine_add_sun(5000);
            if (ok) self.tfSun.text = [NSString stringWithFormat:@"%d", pvz2_engine_get_sun()];
            [self setStatus:ok ? @"已增加 +5000 阳光" : @"当前未进入关卡" isError:!ok];
            break;
        }
        case 103: {
            BOOL ok = pvz2_engine_kill_all_zombies();
            [self setStatus:ok ? @"已执行一键清屏秒杀全部僵尸" : @"当前未进入关卡" isError:!ok];
            break;
        }
        case 104: {
            BOOL ok = pvz2_engine_plantfood_all_plants();
            [self setStatus:ok ? @"已触发全场植物能量豆大招" : @"当前未进入关卡" isError:!ok];
            break;
        }
        case 105: {
            BOOL ok = pvz2_engine_next_wave();
            [self setStatus:ok ? @"已推进至下一波僵尸" : @"当前未进入关卡" isError:!ok];
            break;
        }
        case 106: {
            BOOL ok = pvz2_engine_toggle_fps();
            [self setStatus:ok ? @"已切换 FPS 性能显示" : @"当前未进入关卡" isError:!ok];
            break;
        }
        case 301: {
            PvZ2CheatFlags rec = PvZ2CheatFlagFreePlanting |
                                 PvZ2CheatFlagUnlimitedPlantfood |
                                 PvZ2CheatFlagInvinciblePlants |
                                 PvZ2CheatFlagPlantfoodZombies |
                                 PvZ2CheatFlagSetPlantLevel5 |
                                 PvZ2CheatFlagSetPlantAvatar |
                                 PvZ2CheatFlagHealthBars |
                                 PvZ2CheatFlagPopUpDisabled;
            pvz2_engine_set_all_cheat_flags(rec);
            [self rebuildTabContent];
            [self setStatus:@"已一键开启推荐战斗全家桶强化组合" isError:NO];
            break;
        }
        case 302: {
            pvz2_engine_set_all_cheat_flags(PvZ2CheatFlagNone);
            [self rebuildTabContent];
            [self setStatus:@"已关闭全部强化开关" isError:NO];
            break;
        }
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
        case 406: {
            BOOL ok = pvz2_engine_save_profile();
            [self setStatus:ok ? @"当前档案已立即写入本地存档" : @"未获取到存档" isError:!ok];
            break;
        }
        case 407: {
            BOOL ok = pvz2_engine_unlock_all_levels();
            [self setStatus:ok ? @"已执行全部世界关卡解锁并存档（重进地图刷新）" : @"未获取到存档" isError:!ok];
            break;
        }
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
        case 501: {
            int32_t lv = (int32_t)[self.tfBOLevel.text longLongValue];
            BOOL ok = pvz2_engine_set_battle_order_level(lv);
            [self rebuildTabContent];
            [self setStatus:ok ? [NSString stringWithFormat:@"战令等级已设为 Lv.%d（重进战令界面刷新）", lv] : @"战令管理器未加载" isError:!ok];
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
            [self setStatus:ok ? @"常规战令已一键满级(100) + 豪华特权全开 + 秒杀0钻" : @"战令管理器未加载" isError:!ok];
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
