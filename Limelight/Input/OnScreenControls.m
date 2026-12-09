//
//  OnScreenControls.m
//  Moonlight
//
//  Created by Diego Waxemberg on 12/28/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//
//  Starlight: rewritten as a glass on-screen controller (Xbox, DualSense or Nintendo Switch), laid out
//  like the "Starlight — gamepad overlay" design for iPhone and iPad. The ••• in the middle opens the
//  stream menu. The views never take touches themselves: StreamView hands its touches here first.
//

#import "OnScreenControls.h"
#import "ControllerSupport.h"
#import "Controller.h"
#import "StreamConfiguration.h"
#include "Limelight.h"

typedef NS_ENUM(NSInteger, OSCKind) {
    OSCKindButton,
    OSCKindLeftTrigger,
    OSCKindRightTrigger,
    OSCKindLeftStick,
    OSCKindRightStick,
    OSCKindDpad,
    OSCKindMenu,
};

typedef NS_ENUM(NSInteger, OSCShape) {
    OSCShapePill,
    OSCShapeCircle,
    OSCShapeRounded,
};

@interface OSCElement : NSObject
@property (nonatomic) OSCKind kind;
@property (nonatomic) int flag;
@property (nonatomic) OSCShape shape;
@property (nonatomic) CGRect designFrame;
@property (nonatomic) CGRect frame;
@property (nonatomic, copy) NSString* label;
@property (nonatomic, copy) NSString* symbol;
@property (nonatomic) CGFloat symbolRotation;
@property (nonatomic, strong) NSMutableArray<UIView*>* views;
@property (nonatomic, strong) UIView* glass;
@property (nonatomic, strong) UIView* highlight;
@property (nonatomic, strong) UIView* knob;
@property (nonatomic, strong) NSArray<UIImageView*>* arrows;
@property (nonatomic, strong) UITouch* touch;
@property (nonatomic) int dpadFlags;
@property (nonatomic) CFTimeInterval lastPress;
@property (nonatomic) CFTimeInterval lastRelease;
@property (nonatomic) BOOL clickHeld;
@end

@implementation OSCElement
@end

@implementation OnScreenControls {
    UIView* _view;
    UIView* _container;
    ControllerSupport* _controllerSupport;
    Controller* _controller;

    OnScreenControlsLevel _level;
    OnScreenControlsLevel _builtStyle;
    BOOL _iPad;
    BOOL _visible;
    BOOL _faded;
    BOOL _swapABXY;

    CGSize _designSize;
    CGSize _laidOutSize;
    // Starlight: how far the left and right sides move in, the same on both, just enough to keep clear of the
    // Dynamic Island / notch (0 without one)
    CGFloat _sideInset;
    CGFloat _sideShift;
    CGFloat _scale;
    // Starlight: room for the StreamHUD at the top while it shows (0 otherwise): the triggers, bumpers and the
    // centre row (with the menu's ball) move down by it; sticks, D-pad and face buttons stay
    CGFloat _topInset;

    NSMutableArray<OSCElement*>* _elements;
    NSMutableSet<UITouch*>* _deadTouches;
    
    BOOL _reportedAnchorShown;
    CGPoint _reportedAnchor;
    
    // DualSense: the Touchpad button shows at the start, fades away, and comes back with a tap in the middle
    OSCElement* _touchpad;
    BOOL _touchpadShown;
    NSTimer* _touchpadTimer;
}

// The stream menu's ••• ball (StreamMenuHostController): same size and place with and without this controller
static CGFloat OSCBallSize(BOOL iPad) { return iPad ? 48 : 38; }
static const CGFloat OSCBallTopMargin = 12;
// How far the ball stretches each side while it's held (it grows up to 70 points wider)
static const CGFloat OSCBallStretch = 35;
static const NSTimeInterval OSCTouchpadShowTime = 4;

static const CFTimeInterval STICK_DOUBLE_TAP = 0.3;
static const float STICK_DEAD_ZONE = 0.08f;

- (id) initWithView:(UIView*)view controllerSup:(ControllerSupport*)controllerSupport streamConfig:(StreamConfiguration*)streamConfig {
    self = [super init];
    _view = view;
    _controllerSupport = controllerSupport;
    _controller = [controllerSupport getOscController];
    _swapABXY = streamConfig.swapABXYButtons;
    _iPad = [UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad;
    _designSize = _iPad ? CGSizeMake(1194, 834) : CGSizeMake(874, 402);
    _elements = [NSMutableArray array];
    _deadTouches = [NSMutableSet set];
    _level = OnScreenControlsLevelOff;
    _builtStyle = OnScreenControlsLevelOff;

    _container = [[UIView alloc] initWithFrame:view.bounds];
    _container.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _container.userInteractionEnabled = NO;
    _container.backgroundColor = [UIColor clearColor];
    // Starlight: always dark, like the system's controls over full-screen video and the stream menu's •••,
    // whatever the system appearance (the content behind is the game, not the app)
    _container.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _container.hidden = YES;
    // Starlight: the StreamHUD tells how much room it takes at the top
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(streamHUDInsetChanged:)
                                                 name:@"StarlightStreamHUDInsetChanged" object:nil];
    return self;
}

- (void) streamHUDInsetChanged:(NSNotification*)note {
    CGFloat inset = [note.userInfo[@"inset"] doubleValue];
    if (inset == _topInset) {
        return;
    }
    _topInset = inset;
    _laidOutSize = CGSizeZero;
    if ([self shown]) {
        [UIView animateWithDuration:0.25 animations:^{
            [self layoutIfNeeded];
        }];
        [self reportMenuAnchor];
    }
}

#pragma mark - State

- (void) show {
    _visible = YES;
    [self updateControls];
}

- (void) setLevel:(OnScreenControlsLevel)level {
    _level = level;
    [self updateControls];
}

- (OnScreenControlsLevel) getLevel {
    return _level;
}

// Starlight: drawn on another view (the device's artwork while the stream is on the TV)
- (void) setHostView:(UIView*)view {
    if (view == nil || view == _view) {
        return;
    }
    [self releaseAll];
    [_container removeFromSuperview];
    _view = view;
    _laidOutSize = CGSizeZero;
    [self updateControls];
}

- (void) setFaded:(BOOL)faded {
    if (_faded == faded) {
        return;
    }
    _faded = faded;
    if (faded) {
        [self releaseAll];
    }
    [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        self->_container.alpha = faded ? 0 : 1;
    } completion:nil];
}

- (void) setSwapABXY:(BOOL)swap {
    if (_swapABXY == swap) {
        return;
    }
    _swapABXY = swap;
    _builtStyle = OnScreenControlsLevelOff;
    [self updateControls];
}

- (BOOL) shown {
    return _visible && _level != OnScreenControlsLevelOff;
}

- (BOOL) isVisible {
    return [self shown] && !_faded;
}

- (void) setOnMenuAnchorChanged:(void (^)(BOOL, CGPoint))onMenuAnchorChanged {
    _onMenuAnchorChanged = [onMenuAnchorChanged copy];
    _reportedAnchorShown = NO;
    _reportedAnchor = CGPointZero;
    if (onMenuAnchorChanged != nil) {
        onMenuAnchorChanged(NO, CGPointZero);
    }
    [self reportMenuAnchor];
}

// Where the menu's ball sits: the middle of the centre row, while the controller is shown (also while it's
// faded behind the open menu, so the menu closes back into it)
- (void) reportMenuAnchor {
    BOOL shown = NO;
    CGPoint center = CGPointZero;
    if ([self shown]) {
        for (OSCElement* element in _elements) {
            if (element.kind == OSCKindMenu && !CGRectIsEmpty(element.frame)) {
                shown = YES;
                center = CGPointMake(CGRectGetMidX(element.frame), CGRectGetMidY(element.frame));
            }
        }
    }
    if (shown == _reportedAnchorShown && CGPointEqualToPoint(center, _reportedAnchor)) {
        return;
    }
    _reportedAnchorShown = shown;
    _reportedAnchor = center;
    if (_onMenuAnchorChanged != nil) {
        _onMenuAnchorChanged(shown, center);
    }
}

- (void) updateControls {
    if (![self shown]) {
        [self releaseAll];
        _container.hidden = YES;
        [self reportMenuAnchor];
        return;
    }
    if (_container.superview != _view) {
        _container.frame = _view.bounds;
        [_view addSubview:_container];
    }
    else {
        [_view bringSubviewToFront:_container];
    }
    BOOL appearing = _container.hidden;
    if (_builtStyle != _level) {
        [self releaseAll];
        [self buildStyle:_level];
        appearing = YES;
    }
    [self layoutIfNeeded];
    if (appearing) {
        [self showTouchpad];
    }
    _container.hidden = NO;
    _container.alpha = _faded ? 0 : 1;
    [self reportMenuAnchor];
}

- (void) viewLayoutChanged {
    if ([self shown]) {
        [self layoutIfNeeded];
        [self reportMenuAnchor];
    }
}

#pragma mark - Building

- (OSCElement*) addKind:(OSCKind)kind flag:(int)flag shape:(OSCShape)shape frame:(CGRect)frame label:(NSString*)label symbol:(NSString*)symbol {
    OSCElement* element = [[OSCElement alloc] init];
    element.kind = kind;
    element.flag = flag;
    element.shape = shape;
    element.designFrame = frame;
    element.label = label;
    element.symbol = symbol;
    element.views = [NSMutableArray array];
    [_elements addObject:element];
    return element;
}

// The positions come from the design (874×402 on iPhone, 1194×834 on iPad) and are scaled to the screen
- (void) buildStyle:(OnScreenControlsLevel)style {
    for (OSCElement* element in _elements) {
        for (UIView* view in element.views) {
            [view removeFromSuperview];
        }
    }
    [_elements removeAllObjects];
    [_deadTouches removeAllObjects];
    [_touchpadTimer invalidate];
    _touchpadTimer = nil;
    _touchpad = nil;
    _touchpadShown = NO;
    _builtStyle = style;
    _laidOutSize = CGSizeZero;

    BOOL ds = style == OnScreenControlsLevelDualSense;
    BOOL sw = style == OnScreenControlsLevelSwitch;

    NSString* l2 = ds ? @"L2" : (sw ? @"ZL" : @"LT");
    NSString* l1 = ds ? @"L1" : (sw ? @"L" : @"LB");
    NSString* r2 = ds ? @"R2" : (sw ? @"ZR" : @"RT");
    NSString* r1 = ds ? @"R1" : (sw ? @"R" : @"RB");

    // Face buttons by position: top, left, right, bottom (the PC gets them by position, like an Xbox pad)
    int topFlag = _swapABXY ? X_FLAG : Y_FLAG;
    int leftFlag = _swapABXY ? Y_FLAG : X_FLAG;
    int rightFlag = _swapABXY ? A_FLAG : B_FLAG;
    int bottomFlag = _swapABXY ? B_FLAG : A_FLAG;

    if (_iPad) {
        [self addKind:OSCKindLeftTrigger flag:0 shape:OSCShapePill frame:CGRectMake(44, 28, 104, 44) label:l2 symbol:nil];
        [self addKind:OSCKindButton flag:LB_FLAG shape:OSCShapePill frame:CGRectMake(44, 82.4, 104, 44) label:l1 symbol:nil];
        [self addKind:OSCKindRightTrigger flag:0 shape:OSCShapePill frame:CGRectMake(1046, 28, 104, 44) label:r2 symbol:nil];
        [self addKind:OSCKindButton flag:RB_FLAG shape:OSCShapePill frame:CGRectMake(1046, 82.4, 104, 44) label:r1 symbol:nil];

        if (ds) {
            [self addKind:OSCKindButton flag:TOUCHPAD_FLAG shape:OSCShapeRounded frame:CGRectMake(517.8, 27.6, 158.4, 35.2) label:@"Touchpad" symbol:nil];
            [self addKind:OSCKindButton flag:BACK_FLAG shape:OSCShapeCircle frame:CGRectMake(506.8, 78.2, 44, 44) label:nil symbol:@"line.3.horizontal"].symbolRotation = M_PI_2;
            [self addKind:OSCKindMenu flag:0 shape:OSCShapeCircle frame:CGRectMake(575, 78.2, 44, 44) label:nil symbol:@"ellipsis"];
            [self addKind:OSCKindButton flag:PLAY_FLAG shape:OSCShapeCircle frame:CGRectMake(643.2, 78.2, 44, 44) label:nil symbol:@"line.3.horizontal"];
        }
        else if (sw) {
            [self addKind:OSCKindButton flag:BACK_FLAG shape:OSCShapeCircle frame:CGRectMake(472.7, 34, 44, 44) label:nil symbol:@"minus"];
            [self addKind:OSCKindButton flag:MISC_FLAG shape:OSCShapeCircle frame:CGRectMake(540.9, 34, 44, 44) label:nil symbol:@"record.circle"];
            [self addKind:OSCKindMenu flag:0 shape:OSCShapeCircle frame:CGRectMake(609.1, 34, 44, 44) label:nil symbol:@"ellipsis"];
            [self addKind:OSCKindButton flag:PLAY_FLAG shape:OSCShapeCircle frame:CGRectMake(677.3, 34, 44, 44) label:nil symbol:@"plus"];
        }
        else {
            [self addKind:OSCKindButton flag:BACK_FLAG shape:OSCShapeCircle frame:CGRectMake(506.8, 34, 44, 44) label:nil symbol:@"rectangle.on.rectangle"];
            [self addKind:OSCKindMenu flag:0 shape:OSCShapeCircle frame:CGRectMake(575, 34, 44, 44) label:nil symbol:@"ellipsis"];
            [self addKind:OSCKindButton flag:PLAY_FLAG shape:OSCShapeCircle frame:CGRectMake(643.2, 34, 44, 44) label:nil symbol:@"line.3.horizontal"];
        }

        // Left: stick level with the face buttons, D-pad below it level with the right stick (mirroring it)
        [self addKind:OSCKindLeftStick flag:LS_CLK_FLAG shape:OSCShapeCircle frame:CGRectMake(66, 356, 168, 168) label:nil symbol:nil];
        [self addKind:OSCKindDpad flag:0 shape:OSCShapeRounded frame:CGRectMake(132, 600, 144, 144) label:nil symbol:nil];
        [self addKind:OSCKindRightStick flag:RS_CLK_FLAG shape:OSCShapeCircle frame:CGRectMake(914, 596, 152, 152) label:nil symbol:nil];

        CGRect top = CGRectMake(1028, 338, 64, 64), left = CGRectMake(958, 408, 64, 64);
        CGRect right = CGRectMake(1098, 408, 64, 64), bottom = CGRectMake(1028, 478, 64, 64);
        [self addFaceButtonsTop:top left:left right:right bottom:bottom style:style flags:(int[]){topFlag, leftFlag, rightFlag, bottomFlag}];
    }
    else {
        [self addKind:OSCKindLeftTrigger flag:0 shape:OSCShapePill frame:CGRectMake(70, 22, 74, 32) label:l2 symbol:nil];
        [self addKind:OSCKindButton flag:LB_FLAG shape:OSCShapePill frame:CGRectMake(70, 62, 74, 32) label:l1 symbol:nil];
        [self addKind:OSCKindRightTrigger flag:0 shape:OSCShapePill frame:CGRectMake(730, 22, 74, 32) label:r2 symbol:nil];
        [self addKind:OSCKindButton flag:RB_FLAG shape:OSCShapePill frame:CGRectMake(730, 62, 74, 32) label:r1 symbol:nil];

        if (ds) {
            [self addKind:OSCKindButton flag:TOUCHPAD_FLAG shape:OSCShapeRounded frame:CGRectMake(375.8, 16.6, 122.4, 27.2) label:@"Touchpad" symbol:nil];
            [self addKind:OSCKindButton flag:BACK_FLAG shape:OSCShapeCircle frame:CGRectMake(367.3, 55.7, 34, 34) label:nil symbol:@"line.3.horizontal"].symbolRotation = M_PI_2;
            [self addKind:OSCKindMenu flag:0 shape:OSCShapeCircle frame:CGRectMake(420, 55.7, 34, 34) label:nil symbol:@"ellipsis"];
            [self addKind:OSCKindButton flag:PLAY_FLAG shape:OSCShapeCircle frame:CGRectMake(472.7, 55.7, 34, 34) label:nil symbol:@"line.3.horizontal"];
        }
        else if (sw) {
            [self addKind:OSCKindButton flag:BACK_FLAG shape:OSCShapeCircle frame:CGRectMake(340.95, 26, 34, 34) label:nil symbol:@"minus"];
            [self addKind:OSCKindButton flag:MISC_FLAG shape:OSCShapeCircle frame:CGRectMake(393.65, 26, 34, 34) label:nil symbol:@"record.circle"];
            [self addKind:OSCKindMenu flag:0 shape:OSCShapeCircle frame:CGRectMake(446.35, 26, 34, 34) label:nil symbol:@"ellipsis"];
            [self addKind:OSCKindButton flag:PLAY_FLAG shape:OSCShapeCircle frame:CGRectMake(499.05, 26, 34, 34) label:nil symbol:@"plus"];
        }
        else {
            [self addKind:OSCKindButton flag:BACK_FLAG shape:OSCShapeCircle frame:CGRectMake(367.3, 26, 34, 34) label:nil symbol:@"rectangle.on.rectangle"];
            [self addKind:OSCKindMenu flag:0 shape:OSCShapeCircle frame:CGRectMake(420, 26, 34, 34) label:nil symbol:@"ellipsis"];
            [self addKind:OSCKindButton flag:PLAY_FLAG shape:OSCShapeCircle frame:CGRectMake(472.7, 26, 34, 34) label:nil symbol:@"line.3.horizontal"];
        }

        // Left: stick level with the face buttons, D-pad below it level with the right stick (mirroring it)
        [self addKind:OSCKindLeftStick flag:LS_CLK_FLAG shape:OSCShapeCircle frame:CGRectMake(70, 154, 116, 116) label:nil symbol:nil];
        [self addKind:OSCKindDpad flag:0 shape:OSCShapeRounded frame:CGRectMake(192, 264, 104, 104) label:nil symbol:nil];
        [self addKind:OSCKindRightStick flag:RS_CLK_FLAG shape:OSCShapeCircle frame:CGRectMake(578, 264, 104, 104) label:nil symbol:nil];

        CGRect top = CGRectMake(745, 139, 46, 46), left = CGRectMake(695, 189, 46, 46);
        CGRect right = CGRectMake(795, 189, 46, 46), bottom = CGRectMake(745, 239, 46, 46);
        [self addFaceButtonsTop:top left:left right:right bottom:bottom style:style flags:(int[]){topFlag, leftFlag, rightFlag, bottomFlag}];
    }

    for (OSCElement* element in _elements) {
        [self createViewsFor:element];
        if (element.flag == TOUCHPAD_FLAG) {
            _touchpad = element;
            element.glass.alpha = 0;
        }
    }
}

#pragma mark - Touchpad button (DualSense)

- (void) showTouchpad {
    if (_touchpad == nil) {
        return;
    }
    _touchpadShown = YES;
    [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        self->_touchpad.glass.alpha = 1;
    } completion:nil];
    [self scheduleTouchpadHide];
}

- (void) scheduleTouchpadHide {
    [_touchpadTimer invalidate];
    __weak OnScreenControls* weakSelf = self;
    _touchpadTimer = [NSTimer scheduledTimerWithTimeInterval:OSCTouchpadShowTime repeats:NO block:^(NSTimer* timer) {
        [weakSelf hideTouchpad];
    }];
}

- (void) hideTouchpad {
    _touchpadTimer = nil;
    // Not while a finger is on it (it hides a few seconds after it's let go)
    if (_touchpad == nil || _touchpad.touch != nil) {
        return;
    }
    _touchpadShown = NO;
    [UIView animateWithDuration:0.6 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        self->_touchpad.glass.alpha = 0;
    } completion:nil];
}

// The middle of the screen, where a tap brings the Touchpad button back
- (BOOL) pointInTouchpadRevealZone:(CGPoint)point {
    CGRect bounds = _view.bounds;
    return fabs(point.x - CGRectGetMidX(bounds)) <= bounds.size.width * 0.2 &&
           fabs(point.y - CGRectGetMidY(bounds)) <= bounds.size.height * 0.25;
}

- (void) addFaceButtonsTop:(CGRect)top left:(CGRect)left right:(CGRect)right bottom:(CGRect)bottom style:(OnScreenControlsLevel)style flags:(int*)flags {
    CGRect frames[4] = { top, left, right, bottom };
    NSArray* labels;
    NSArray* symbols;
    switch (style) {
        case OnScreenControlsLevelDualSense:
            symbols = @[@"triangle", @"square", @"circle", @"xmark"];
            break;
        case OnScreenControlsLevelSwitch:
            labels = @[@"X", @"Y", @"A", @"B"];
            break;
        default:
            labels = @[@"Y", @"X", @"B", @"A"];
            break;
    }
    for (int i = 0; i < 4; i++) {
        [self addKind:OSCKindButton flag:flags[i] shape:OSCShapeCircle frame:frames[i]
                label:labels != nil ? labels[i] : nil symbol:symbols != nil ? symbols[i] : nil];
    }
}

static UIView* OSCMakeGlass(void) {
    UIVisualEffectView* view;
    if (@available(iOS 26.0, tvOS 26.0, *)) {
        view = [[UIVisualEffectView alloc] initWithEffect:[UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular]];
    }
    else {
#if TARGET_OS_TV
        // tvOS has no "system" materials; the Apple TV app doesn't show the on-screen gamepad anyway
        view = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
#else
        view = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
#endif
        view.contentView.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
        view.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.3].CGColor;
        view.layer.borderWidth = 1;
        view.clipsToBounds = YES;
    }
    view.userInteractionEnabled = NO;
    view.layer.cornerCurve = kCACornerCurveContinuous;
    return view;
}

static UIView* OSCContentView(UIView* glass) {
    return [glass isKindOfClass:[UIVisualEffectView class]] ? ((UIVisualEffectView*)glass).contentView : glass;
}

- (void) createViewsFor:(OSCElement*)element {
    switch (element.kind) {
        case OSCKindMenu:
            // The ••• is the stream menu's own ball, placed here (it opens into the menu and comes back)
            break;
        case OSCKindLeftStick:
        case OSCKindRightStick: {
            UIView* glass = OSCMakeGlass();
            [_container addSubview:glass];
            [element.views addObject:glass];
            element.glass = glass;

            UIView* knob = [[UIView alloc] init];
            knob.userInteractionEnabled = NO;
            knob.backgroundColor = [UIColor colorWithWhite:1 alpha:0.62];
            knob.layer.shadowColor = [UIColor blackColor].CGColor;
            knob.layer.shadowOpacity = 0.25;
            knob.layer.shadowRadius = 7;
            knob.layer.shadowOffset = CGSizeMake(0, 6);
            [_container addSubview:knob];
            [element.views addObject:knob];
            element.knob = knob;
            break;
        }
        case OSCKindDpad: {
            UIView* vertical = OSCMakeGlass();
            UIView* horizontal = OSCMakeGlass();
            [_container addSubview:vertical];
            [_container addSubview:horizontal];
            [element.views addObjectsFromArray:@[vertical, horizontal]];

            NSMutableArray* arrows = [NSMutableArray array];
            NSArray* names = @[@"arrowtriangle.up.fill", @"arrowtriangle.down.fill", @"arrowtriangle.left.fill", @"arrowtriangle.right.fill"];
            for (NSString* name in names) {
                UIImageView* arrow = [[UIImageView alloc] init];
                arrow.contentMode = UIViewContentModeCenter;
                arrow.tintColor = [UIColor colorWithWhite:1 alpha:0.85];
                arrow.userInteractionEnabled = NO;
                arrow.accessibilityIdentifier = name;
                [_container addSubview:arrow];
                [element.views addObject:arrow];
                [arrows addObject:arrow];
            }
            element.arrows = arrows;
            break;
        }
        default: {
            UIView* glass = OSCMakeGlass();
            [_container addSubview:glass];
            [element.views addObject:glass];
            element.glass = glass;

            UIView* content = OSCContentView(glass);
            UIView* highlight = [[UIView alloc] init];
            highlight.backgroundColor = [UIColor colorWithWhite:1 alpha:0.35];
            highlight.alpha = 0;
            highlight.userInteractionEnabled = NO;
            highlight.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [content addSubview:highlight];
            element.highlight = highlight;

            if (element.label != nil) {
                UILabel* label = [[UILabel alloc] init];
                label.text = element.label;
                label.textColor = [UIColor colorWithWhite:1 alpha:element.flag == TOUCHPAD_FLAG ? 0.9 : 1];
                label.textAlignment = NSTextAlignmentCenter;
                label.tag = 1;
                label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                [content addSubview:label];
            }
            else if (element.symbol != nil) {
                UIImageView* image = [[UIImageView alloc] init];
                image.contentMode = UIViewContentModeCenter;
                image.tintColor = [UIColor whiteColor];
                image.tag = 2;
                image.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                [content addSubview:image];
            }
            break;
        }
    }
}

#pragma mark - Layout

- (CGRect) mapDesignFrame:(CGRect)design {
    CGSize D = _designSize;
    CGSize V = _view.bounds.size;
    CGFloat s = _scale;
    CGFloat w = design.size.width * s;
    CGFloat h = design.size.height * s;
    CGFloat cx = CGRectGetMidX(design);
    CGFloat cy = CGRectGetMidY(design);
    CGFloat x, y;
    // Things on the left stay at the left edge, on the right at the right edge, in the middle centred
    if (cx < D.width * 0.35) {
        x = design.origin.x * s + _sideShift;
    }
    else if (cx > D.width * 0.65) {
        x = V.width - (D.width - CGRectGetMaxX(design)) * s - w - _sideShift;
    }
    else {
        x = V.width / 2 + (cx - D.width / 2) * s - w / 2;
    }
    if (cy < D.height / 2) {
        y = design.origin.y * s;
    }
    else {
        y = V.height - (D.height - CGRectGetMaxY(design)) * s - h;
    }
    return CGRectMake(x, y, w, h);
}

// The centre row sits on the stream menu's ••• ball, at the top centre of the screen (where it is without this
// controller too): Share / View / − on its left, Start / Options / + on its right, leaving room for the ball to
// stretch. The Switch's Capture goes beside −. The DualSense's Touchpad button goes just below the row.
// Returns CGRectNull for everything else.
- (CGRect) centreRowFrame:(OSCElement*)element {
    BOOL row = element.kind == OSCKindMenu || element.flag == BACK_FLAG || element.flag == PLAY_FLAG ||
               element.flag == MISC_FLAG || element.flag == TOUCHPAD_FLAG;
    if (!row) {
        return CGRectNull;
    }
    CGFloat ball = OSCBallSize(_iPad);
    CGFloat midX = CGRectGetMidX(_view.bounds);
    CGFloat centerY = _view.safeAreaInsets.top + OSCBallTopMargin + _topInset + ball / 2;
    CGFloat button = (_iPad ? 44 : 34) * _scale;
    CGFloat gap = 8 * _scale;
    CGFloat sideOffset = ball / 2 + OSCBallStretch + gap + button / 2;
    
    if (element.kind == OSCKindMenu) {
        return CGRectMake(midX - ball / 2, centerY - ball / 2, ball, ball);
    }
    if (element.flag == TOUCHPAD_FLAG) {
        CGSize size = CGSizeMake(element.designFrame.size.width * _scale, element.designFrame.size.height * _scale);
        CGFloat top = centerY + ball / 2 + 10 * _scale;
        return CGRectMake(midX - size.width / 2, top, size.width, size.height);
    }
    CGFloat x;
    if (element.flag == PLAY_FLAG) {
        x = midX + sideOffset;
    }
    else if (element.flag == BACK_FLAG) {
        x = midX - sideOffset;
    }
    else {
        // Capture, outside −
        x = midX - sideOffset - button - 18 * _scale;
    }
    return CGRectMake(x - button / 2, centerY - button / 2, button, button);
}

- (void) layoutIfNeeded {
    CGSize size = _view.bounds.size;
    UIEdgeInsets safe = _view.safeAreaInsets;
    CGFloat sideInset = MAX(safe.left, safe.right);
    if (size.width <= 0 || size.height <= 0 ||
        (CGSizeEqualToSize(size, _laidOutSize) && sideInset == _sideInset)) {
        return;
    }
    _laidOutSize = size;
    _sideInset = sideInset;
    _scale = MIN(size.width / _designSize.width, size.height / _designSize.height);
    _container.frame = _view.bounds;

    // Laid out as designed; if something at the sides would sit under the Dynamic Island / notch, both sides
    // move in by the same amount, just enough to clear it
    CGFloat edge = CGFLOAT_MAX;
    for (OSCElement* element in _elements) {
        if (!CGRectIsNull([self centreRowFrame:element])) {
            continue;
        }
        CGRect d = element.designFrame;
        if (CGRectGetMidX(d) < _designSize.width * 0.35) {
            edge = MIN(edge, d.origin.x * _scale);
        }
        else if (CGRectGetMidX(d) > _designSize.width * 0.65) {
            edge = MIN(edge, (_designSize.width - CGRectGetMaxX(d)) * _scale);
        }
    }
    _sideShift = (edge == CGFLOAT_MAX) ? 0 : MAX(0, sideInset - edge);

    for (OSCElement* element in _elements) {
        CGRect frame = [self centreRowFrame:element] ;
        if (CGRectIsNull(frame)) {
            frame = [self mapDesignFrame:element.designFrame];
            // Starlight: the top row (triggers and bumpers) makes room for the StreamHUD too
            if (element.kind == OSCKindLeftTrigger || element.kind == OSCKindRightTrigger ||
                element.flag == LB_FLAG || element.flag == RB_FLAG) {
                frame.origin.y += _topInset;
            }
        }
        element.frame = frame;
        CGFloat side = MIN(frame.size.width, frame.size.height);

        switch (element.kind) {
            case OSCKindLeftStick:
            case OSCKindRightStick: {
                element.glass.frame = frame;
                element.glass.layer.cornerRadius = frame.size.width / 2;
                CGFloat knobSize = frame.size.width * 0.46;
                element.knob.bounds = CGRectMake(0, 0, knobSize, knobSize);
                element.knob.layer.cornerRadius = knobSize / 2;
                element.knob.center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
                break;
            }
            case OSCKindDpad: {
                CGFloat third = frame.size.width / 3;
                UIView* vertical = element.views[0];
                UIView* horizontal = element.views[1];
                vertical.frame = CGRectMake(frame.origin.x + third, frame.origin.y, third, frame.size.height);
                horizontal.frame = CGRectMake(frame.origin.x, frame.origin.y + third, frame.size.width, third);
                vertical.layer.cornerRadius = third * 0.28;
                horizontal.layer.cornerRadius = third * 0.28;
                UIImageSymbolConfiguration* config = [UIImageSymbolConfiguration configurationWithPointSize:third * 0.3 weight:UIImageSymbolWeightBold];
                CGRect cells[4] = {
                    CGRectMake(frame.origin.x + third, frame.origin.y, third, third),
                    CGRectMake(frame.origin.x + third, frame.origin.y + 2 * third, third, third),
                    CGRectMake(frame.origin.x, frame.origin.y + third, third, third),
                    CGRectMake(frame.origin.x + 2 * third, frame.origin.y + third, third, third),
                };
                for (int i = 0; i < 4; i++) {
                    UIImageView* arrow = element.arrows[i];
                    arrow.frame = cells[i];
                    arrow.image = [UIImage systemImageNamed:arrow.accessibilityIdentifier withConfiguration:config];
                }
                break;
            }
            case OSCKindMenu:
                break;
            default: {
                element.glass.frame = frame;
                CGFloat radius;
                switch (element.shape) {
                    case OSCShapeCircle: radius = side / 2; break;
                    case OSCShapePill: radius = frame.size.height / 2; break;
                    default: radius = frame.size.height * 0.375; break;
                }
                element.glass.layer.cornerRadius = radius;
                element.highlight.frame = element.glass.bounds;
                element.highlight.layer.cornerRadius = radius;

                UIView* content = OSCContentView(element.glass);
                UILabel* label = [content viewWithTag:1];
                if ([label isKindOfClass:[UILabel class]]) {
                    label.frame = content.bounds;
                    CGFloat fontSize = element.flag == TOUCHPAD_FLAG ? frame.size.height * 0.37 : frame.size.height * (element.shape == OSCShapeCircle ? 0.42 : 0.41);
                    label.font = [UIFont systemFontOfSize:fontSize weight:UIFontWeightBold];
                }
                UIImageView* image = [content viewWithTag:2];
                if ([image isKindOfClass:[UIImageView class]]) {
                    image.frame = content.bounds;
                    BOOL face = element.flag == A_FLAG || element.flag == B_FLAG || element.flag == X_FLAG || element.flag == Y_FLAG;
                    UIImageSymbolConfiguration* config = [UIImageSymbolConfiguration configurationWithPointSize:side * (face ? 0.4 : 0.42)
                                                                                                        weight:UIImageSymbolWeightBold];
                    image.image = [UIImage systemImageNamed:element.symbol withConfiguration:config];
                    image.transform = CGAffineTransformMakeRotation(element.symbolRotation);
                }
                break;
            }
        }
    }
}

#pragma mark - Touches

- (BOOL) takesTouches {
    return [self shown] && !_faded && _elements.count > 0;
}

// The control under a touch (with a little slack around each), the nearest one if several
- (OSCElement*) elementAtPoint:(CGPoint)point slack:(CGFloat)slack {
    OSCElement* best = nil;
    CGFloat bestDistance = CGFLOAT_MAX;
    for (OSCElement* element in _elements) {
        if (element.kind == OSCKindMenu || (element == _touchpad && !_touchpadShown)) {
            continue;
        }
        CGRect area = CGRectInset(element.frame, -slack, -slack);
        if (!CGRectContainsPoint(area, point)) {
            continue;
        }
        CGFloat dx = point.x - CGRectGetMidX(element.frame);
        CGFloat dy = point.y - CGRectGetMidY(element.frame);
        CGFloat distance = dx * dx + dy * dy;
        if (distance < bestDistance) {
            bestDistance = distance;
            best = element;
        }
    }
    return best;
}

- (OSCElement*) elementForTouch:(UITouch*)touch {
    for (OSCElement* element in _elements) {
        if (element.touch == touch) {
            return element;
        }
    }
    return nil;
}

- (void) setPressed:(BOOL)pressed element:(OSCElement*)element {
    [UIView animateWithDuration:pressed ? 0.06 : 0.18 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        element.highlight.alpha = pressed ? 1 : 0;
        element.glass.transform = pressed ? CGAffineTransformMakeScale(0.92, 0.92) : CGAffineTransformIdentity;
    } completion:nil];
}

- (void) updateStick:(OSCElement*)element point:(CGPoint)point {
    CGPoint center = CGPointMake(CGRectGetMidX(element.frame), CGRectGetMidY(element.frame));
    CGFloat radius = element.frame.size.width / 2;
    CGFloat dx = (point.x - center.x) / radius;
    CGFloat dy = (point.y - center.y) / radius;
    CGFloat length = sqrt(dx * dx + dy * dy);
    if (length > 1) {
        dx /= length;
        dy /= length;
        length = 1;
    }
    float x = length < STICK_DEAD_ZONE ? 0 : dx;
    float y = length < STICK_DEAD_ZONE ? 0 : dy;
    short stickX = (short)(x * 0x7FFE);
    short stickY = (short)(-y * 0x7FFE);
    if (element.kind == OSCKindLeftStick) {
        [_controllerSupport updateLeftStick:_controller x:stickX y:stickY];
    }
    else {
        [_controllerSupport updateRightStick:_controller x:stickX y:stickY];
    }
    CGFloat travel = radius * 0.5;
    element.knob.center = CGPointMake(center.x + dx * travel, center.y + dy * travel);
}

- (void) centerStick:(OSCElement*)element {
    if (element.kind == OSCKindLeftStick) {
        [_controllerSupport updateLeftStick:_controller x:0 y:0];
    }
    else {
        [_controllerSupport updateRightStick:_controller x:0 y:0];
    }
    [UIView animateWithDuration:0.15 animations:^{
        element.knob.center = CGPointMake(CGRectGetMidX(element.frame), CGRectGetMidY(element.frame));
    }];
}

- (void) updateDpad:(OSCElement*)element point:(CGPoint)point {
    CGPoint center = CGPointMake(CGRectGetMidX(element.frame), CGRectGetMidY(element.frame));
    CGFloat dx = point.x - center.x;
    CGFloat dy = point.y - center.y;
    CGFloat dead = element.frame.size.width / 6 * 0.6;
    int flags = 0;
    if (fabs(dx) > dead || fabs(dy) > dead) {
        // Diagonals when the touch is between two directions
        CGFloat angle = atan2(-dy, dx);
        CGFloat degrees = angle * 180 / M_PI;
        if (degrees < 0) {
            degrees += 360;
        }
        if (degrees < 67.5 || degrees >= 292.5) flags |= RIGHT_FLAG;
        if (degrees >= 22.5 && degrees < 157.5) flags |= UP_FLAG;
        if (degrees >= 112.5 && degrees < 247.5) flags |= LEFT_FLAG;
        if (degrees >= 202.5 && degrees < 337.5) flags |= DOWN_FLAG;
    }
    [self setDpadFlags:flags element:element];
}

- (void) setDpadFlags:(int)flags element:(OSCElement*)element {
    if (flags == element.dpadFlags) {
        return;
    }
    int all = UP_FLAG | DOWN_FLAG | LEFT_FLAG | RIGHT_FLAG;
    [_controllerSupport clearButtonFlag:_controller flags:all & ~flags];
    [_controllerSupport setButtonFlag:_controller flags:flags];
    element.dpadFlags = flags;
    int arrowFlags[4] = { UP_FLAG, DOWN_FLAG, LEFT_FLAG, RIGHT_FLAG };
    for (int i = 0; i < 4; i++) {
        element.arrows[i].tintColor = [UIColor colorWithWhite:1 alpha:(flags & arrowFlags[i]) ? 1 : 0.85];
        element.arrows[i].transform = (flags & arrowFlags[i]) ? CGAffineTransformMakeScale(1.25, 1.25) : CGAffineTransformIdentity;
    }
}

- (void) press:(OSCElement*)element touch:(UITouch*)touch point:(CGPoint)point {
    element.touch = touch;
    CFTimeInterval now = CACurrentMediaTime();
    switch (element.kind) {
        case OSCKindButton:
            [_controllerSupport setButtonFlag:_controller flags:element.flag];
            [self setPressed:YES element:element];
            if (element == _touchpad) {
                [_touchpadTimer invalidate];
                _touchpadTimer = nil;
            }
            break;
        case OSCKindLeftTrigger:
            [_controllerSupport updateLeftTrigger:_controller left:0xFF];
            [self setPressed:YES element:element];
            break;
        case OSCKindRightTrigger:
            [_controllerSupport updateRightTrigger:_controller right:0xFF];
            [self setPressed:YES element:element];
            break;
        case OSCKindLeftStick:
        case OSCKindRightStick:
            // Double-tap and hold the stick to click it (L3 / R3)
            if (now - element.lastRelease < STICK_DOUBLE_TAP && element.lastRelease - element.lastPress < STICK_DOUBLE_TAP) {
                [_controllerSupport setButtonFlag:_controller flags:element.flag];
                element.clickHeld = YES;
            }
            element.lastPress = now;
            [self updateStick:element point:point];
            break;
        case OSCKindDpad:
            [self updateDpad:element point:point];
            break;
        case OSCKindMenu:
            [self setPressed:YES element:element];
            break;
    }
}

// Returns YES if the menu should open (the ••• was tapped)
- (BOOL) release:(OSCElement*)element point:(CGPoint)point cancelled:(BOOL)cancelled {
    BOOL openMenu = NO;
    switch (element.kind) {
        case OSCKindButton:
            [_controllerSupport clearButtonFlag:_controller flags:element.flag];
            [self setPressed:NO element:element];
            if (element == _touchpad) {
                [self scheduleTouchpadHide];
            }
            break;
        case OSCKindLeftTrigger:
            [_controllerSupport updateLeftTrigger:_controller left:0];
            [self setPressed:NO element:element];
            break;
        case OSCKindRightTrigger:
            [_controllerSupport updateRightTrigger:_controller right:0];
            [self setPressed:NO element:element];
            break;
        case OSCKindLeftStick:
        case OSCKindRightStick:
            if (element.clickHeld) {
                [_controllerSupport clearButtonFlag:_controller flags:element.flag];
                element.clickHeld = NO;
            }
            element.lastRelease = CACurrentMediaTime();
            [self centerStick:element];
            break;
        case OSCKindDpad:
            [self setDpadFlags:0 element:element];
            break;
        case OSCKindMenu:
            [self setPressed:NO element:element];
            openMenu = !cancelled && CGRectContainsPoint(CGRectInset(element.frame, -20 * _scale, -20 * _scale), point);
            break;
    }
    element.touch = nil;
    return openMenu;
}

- (void) releaseAll {
    BOOL updated = NO;
    for (OSCElement* element in _elements) {
        if (element.touch != nil) {
            [self release:element point:CGPointZero cancelled:YES];
            updated = YES;
        }
    }
    [_deadTouches removeAllObjects];
    if (updated) {
        [_controllerSupport updateFinished:_controller];
    }
}

- (BOOL) handleTouchDownEvent:(NSSet*)touches {
    if (![self takesTouches]) {
        return NO;
    }
    [self layoutIfNeeded];

    BOOL handled = NO;
    BOOL updated = NO;
    for (UITouch* touch in touches) {
        CGPoint point = [touch locationInView:_view];
        OSCElement* element = [self elementAtPoint:point slack:8 * _scale];
        if (element != nil && element.touch == nil) {
            [self press:element touch:touch point:point];
            handled = YES;
            updated = YES;
        }
        else if ([self elementAtPoint:point slack:26 * _scale] != nil) {
            // Near a control: kept from moving the mouse
            [_deadTouches addObject:touch];
            handled = YES;
        }
        else if (_touchpad != nil && !_touchpadShown && [self pointInTouchpadRevealZone:point]) {
            // A tap in the middle brings the Touchpad button back (and isn't sent to the PC)
            [self showTouchpad];
            [_deadTouches addObject:touch];
            handled = YES;
        }
    }
    if (updated) {
        [_controllerSupport updateFinished:_controller];
    }
    return handled;
}

- (BOOL) handleTouchMovedEvent:(NSSet*)touches {
    if (![self takesTouches]) {
        return NO;
    }
    BOOL handled = NO;
    BOOL updated = NO;
    for (UITouch* touch in touches) {
        OSCElement* element = [self elementForTouch:touch];
        if (element != nil) {
            CGPoint point = [touch locationInView:_view];
            if (element.kind == OSCKindLeftStick || element.kind == OSCKindRightStick) {
                [self updateStick:element point:point];
                updated = YES;
            }
            else if (element.kind == OSCKindDpad) {
                [self updateDpad:element point:point];
                updated = YES;
            }
            handled = YES;
        }
        else if ([_deadTouches containsObject:touch]) {
            handled = YES;
        }
    }
    if (updated) {
        [_controllerSupport updateFinished:_controller];
    }
    return handled;
}

- (BOOL) finishTouches:(NSSet*)touches cancelled:(BOOL)cancelled {
    BOOL handled = NO;
    BOOL updated = NO;
    BOOL openMenu = NO;
    for (UITouch* touch in touches) {
        OSCElement* element = [self elementForTouch:touch];
        if (element != nil) {
            if ([self release:element point:[touch locationInView:_view] cancelled:cancelled]) {
                openMenu = YES;
            }
            handled = YES;
            updated = YES;
        }
        if ([_deadTouches containsObject:touch]) {
            [_deadTouches removeObject:touch];
            handled = YES;
        }
    }
    if (updated) {
        [_controllerSupport updateFinished:_controller];
    }
    if (openMenu) {
        [_controllerSupport oscMenuTapped];
    }
    return handled;
}

- (BOOL) handleTouchUpEvent:(NSSet*)touches {
    return [self finishTouches:touches cancelled:NO];
}

- (void) handleTouchCancelledEvent:(NSSet*)touches {
    [self finishTouches:touches cancelled:YES];
}

@end
