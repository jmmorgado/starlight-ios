//
//  StreamFrameViewController.m
//  Moonlight
//
//  Created by Diego Waxemberg on 1/18/14.
//  Copyright (c) 2015 Moonlight Stream. All rights reserved.
//

#import "StreamFrameViewController.h"
#import "HttpManager.h"
#import "MainFrameViewController.h"
#import "VideoDecoderRenderer.h"
#import "StreamManager.h"
#import "ControllerSupport.h"
#import "DataManager.h"
#import "AppDelegate.h"
#if !TARGET_OS_TV
#import "SteamGridDBManager.h"
#endif

#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <Limelight.h>

#if !TARGET_OS_TV
#import <AVKit/AVKit.h>
#endif

#if TARGET_OS_TV
#import <AVFoundation/AVDisplayCriteria.h>
#import <AVKit/AVDisplayManager.h>
#import <AVKit/UIWindow.h>
#endif

@interface AVDisplayCriteria()
@property(readonly) int videoDynamicRange;
@property(readonly, nonatomic) float refreshRate;
- (id)initWithRefreshRate:(float)arg1 videoDynamicRange:(int)arg2;
@end

#if !TARGET_OS_TV
@interface StreamFrameViewController () <AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate, UIGestureRecognizerDelegate>
@end
#endif

#if !TARGET_OS_TV
// Starlight: the device's artwork in Second Screen. Touches go to the touch controls first; a plain
// one-finger tap anywhere else opens the stream menu.
@interface StarlightCompanionView : UIView
@property (nonatomic, weak) StreamView* streamView;
@property (nonatomic, copy) void (^onTap)(void);
@end

@implementation StarlightCompanionView {
    BOOL _used;
    NSUInteger _mostTouches;
    CFTimeInterval _gestureStart;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    self.multipleTouchEnabled = YES;
    self.backgroundColor = [UIColor clearColor];
    return self;
}

// The device rotated: the touch controls follow this view's size
- (void)layoutSubviews {
    [super layoutSubviews];
    [self.streamView companionLayoutChanged];
}

- (BOOL)allTouchesFinished:(UIEvent*)event {
    for (UITouch* touch in [event allTouches]) {
        if (touch.phase != UITouchPhaseEnded && touch.phase != UITouchPhaseCancelled) {
            return NO;
        }
    }
    return YES;
}

- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    if ([[event allTouches] count] == touches.count) {
        _used = NO;
        _mostTouches = 0;
        _gestureStart = CACurrentMediaTime();
    }
    _mostTouches = MAX(_mostTouches, [[event allTouches] count]);
    if ([self.streamView companionTouchesBegan:touches]) {
        _used = YES;
    }
}

- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    if ([self.streamView companionTouchesMoved:touches]) {
        _used = YES;
    }
}

- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    if ([self.streamView companionTouchesEnded:touches]) {
        _used = YES;
    }
    if ([self allTouchesFinished:event] && !_used && _mostTouches == 1 &&
        CACurrentMediaTime() - _gestureStart < 0.5 && self.onTap != nil) {
        self.onTap();
    }
}

- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    [self.streamView companionTouchesCancelled:touches];
    _used = YES;
}

@end
#endif

@implementation StreamFrameViewController {
    ControllerSupport *_controllerSupport;
    StreamManager *_streamMan;
    TemporarySettings *_settings;
    NSTimer *_inactivityTimer;
    NSTimer *_statsUpdateTimer;
    NSTimer *_guestsTimer;
    NSTimer *_launcherTimer;
    UIView *_curtainView;
    UILabel *_curtainStatus;
    UIButton *_curtainButton;
    NSTimer *_curtainTimer;
    BOOL _curtainSeenActive;
    BOOL _curtainRequestInFlight;
    NSDate *_curtainStart;
    NSDate *_curtainFirstFrame;
    NSDate *_curtainLastAnswer;
    NSDate *_curtainAttentionSince;
    NSDate *_launcherWatchUntil;
    BOOL _launcherNoteShown;
    BOOL _launcherRequestInFlight;
    UIVisualEffectView *_launcherBanner;
    BOOL _guestsRequestInFlight;
    UITapGestureRecognizer *_menuTapGestureRecognizer;
    UITapGestureRecognizer *_menuDoubleTapGestureRecognizer;
    UITapGestureRecognizer *_playPauseTapGestureRecognizer;
    UITextView *_overlayView;
    // Starlight: the statistics as a Liquid Glass capsule (StreamHUD) instead of the text overlay
#if !TARGET_OS_TV
    StarlightStreamHUD *_statsHUD;
#endif
    CGFloat _statsHUDInset;
    UILabel *_stageLabel;
    UILabel *_tipLabel;
    UIActivityIndicatorView *_spinner;
    StreamView *_streamView;
    UIView *_loadingBackground;
#if !TARGET_OS_TV
    StarlightStreamMenu *_streamMenu;
#else
    // Starlight: the stream menu on Apple TV (TVStreamMenu.swift), and reconnecting with new settings
    StarlightTVStreamMenu *_tvMenu;
    BOOL _tvConnectionReady;
    BOOL _tvReconnecting;
    // Rubylight on Apple TV: the shared Rubylight code below talks to "_streamMenu" (the same menu as _tvMenu,
    // with the same setGuests:, setQuickSuspend:, showNotice:, isOpen and viewController) and uses these too
    StarlightTVStreamMenu *_streamMenu;
    BOOL _connectionReady;
    BOOL _leavingStream;
    BOOL _quickSuspended;
    BOOL _quickSuspendBusy;
    NSUInteger _quickSuspendMenuSession;
#endif
    UIScrollView *_scrollView;
    BOOL _userIsInteracting;
    CGSize _keyboardSize;
    
#if !TARGET_OS_TV
    // Starlight: without the on-screen controller, a long press at the top centre opens the stream menu
    UILongPressGestureRecognizer *_menuPressRecognizer;
    CADisplayLink *_menuPressLink;
    CFTimeInterval _menuPressStart;
    // Starlight: Rubylight's Quick Suspend (the game frozen on the PC while the menu is open)
    BOOL _quickSuspended;
    BOOL _quickSuspendBusy;
    NSUInteger _quickSuspendMenuSession;
    // Where the on-screen controller wants the menu's ••• ball (in the stream view)
    BOOL _menuAnchorShown;
    CGPoint _menuAnchor;
    
    // Starlight: Picture in Picture (AVPictureInPictureController, iOS 15+)
    id _pipController;
    BOOL _pipStarting;
    BOOL _pipActive;
    BOOL _pipRestoring;
    BOOL _leavingStream;
    BOOL _menuOnDevice;
    
    // Starlight: second screen (stream on the TV, companion panel on the iPhone)
    UIWindow *_externalWindow;
    UIViewController *_companionVC;
    // Choice made in the stream menu for this stream: 0 = follow Settings, 1 = TV only, 2 = mirror
    NSInteger _externalOverride;
    
    // Starlight: reconnecting at another resolution when the stream changes screens
    BOOL _connectionReady;
    BOOL _reconnecting;
#endif
}

#if !TARGET_OS_TV
+ (void)applyResolutionToConfig:(StreamConfiguration*)config settings:(TemporarySettings*)settings tvScreen:(UIScreen*)tvScreen {
    config.frameRate = [settings.framerate intValue];
    // Don't stream more FPS than the display can show
    if (config.frameRate > [UIScreen mainScreen].maximumFramesPerSecond) {
        config.frameRate = (int)[UIScreen mainScreen].maximumFramesPerSecond;
    }
    config.width = [settings.width intValue];
    config.height = [settings.height intValue];
    
    if (tvScreen == nil) {
        return;
    }
    id match = [[NSUserDefaults standardUserDefaults] objectForKey:@"StarlightExternalMatchResolution"];
    if (match != nil && ![match boolValue]) {
        return;
    }
    CGSize size = tvScreen.currentMode != nil ? tvScreen.currentMode.size : tvScreen.nativeBounds.size;
    int width = (int)MAX(size.width, size.height);
    int height = (int)MIN(size.width, size.height);
    if (width <= 0 || height <= 0) {
        return;
    }
    if (width > 3840 || height > 2160) {
        // Keep the TV's shape, capped at 4K
        double scale = MIN(3840.0 / width, 2160.0 / height);
        width = (int)(width * scale);
        height = (int)(height * scale);
    }
    config.width = width & ~1;
    config.height = height & ~1;
    if (tvScreen.maximumFramesPerSecond > 0 && config.frameRate > tvScreen.maximumFramesPerSecond) {
        config.frameRate = (int)tvScreen.maximumFramesPerSecond;
    }
    Log(LOG_I, @"External display: streaming at %dx%d %d FPS", config.width, config.height, config.frameRate);
}
#endif

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    
#if !TARGET_OS_TV
    [[self revealViewController] setPrimaryViewController:self];
    
    // The TV may have connected while this screen was still being pushed
    if (_externalWindow != nil) {
        [self showCompanionPanel];
    }
#endif
}

#if TARGET_OS_TV
// Starlight: Back and Play/Pause on the Siri Remote open the stream menu instead of leaving the stream
// (leaving is done from the menu). With the menu open, Back goes back a page or closes it; Play/Pause closes it.
- (void)controllerPauseButtonPressed:(id)sender {
    if (_tvMenu.isOpen) {
        [_tvMenu back];
    }
    else {
        [self openTVMenu];
    }
}
- (void)controllerPlayPauseButtonPressed:(id)sender {
    if (_tvMenu.isOpen) {
        [_tvMenu close];
    }
    else {
        [self openTVMenu];
    }
}
#endif


- (void)viewDidLoad
{
    [super viewDidLoad];
    
    [self.navigationController setNavigationBarHidden:YES animated:YES];
    
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    
#if TARGET_OS_TV
    _settings = [[[DataManager alloc] init] getSettings];
#else
    _settings = [MainFrameViewController settingsForHost:self.streamConfig.hostUUID];
#endif
    
    _stageLabel = [[UILabel alloc] init];
    [_stageLabel setUserInteractionEnabled:NO];
    if (self.streamConfig.joiningDevice.length > 0) {
        // Rubylight may ask the player first (it waits up to 45 s for an answer)
        [_stageLabel setText:[NSString stringWithFormat:@"Asking %@ to let you join...", self.streamConfig.joiningDevice]];
    }
    else {
        [_stageLabel setText:[NSString stringWithFormat:@"Starting %@...", self.streamConfig.appName]];
    }
    [_stageLabel sizeToFit];
    _stageLabel.textAlignment = NSTextAlignmentCenter;
    _stageLabel.textColor = [UIColor whiteColor];
    _stageLabel.center = CGPointMake(self.view.frame.size.width / 2, self.view.frame.size.height / 2);
    
    _spinner = [[UIActivityIndicatorView alloc] init];
    [_spinner setUserInteractionEnabled:NO];
#if TARGET_OS_TV
    [_spinner setActivityIndicatorViewStyle:UIActivityIndicatorViewStyleWhiteLarge];
#else
    [_spinner setActivityIndicatorViewStyle:UIActivityIndicatorViewStyleWhite];
#endif
    [_spinner sizeToFit];
    [_spinner startAnimating];
    _spinner.center = CGPointMake(self.view.frame.size.width / 2, self.view.frame.size.height / 2 - _stageLabel.frame.size.height - _spinner.frame.size.height);
    
    _controllerSupport = [[ControllerSupport alloc] initWithConfig:self.streamConfig delegate:self];
    _inactivityTimer = nil;
    
    _streamView = [[StreamView alloc] initWithFrame:self.view.frame];
    [_streamView setupStreamView:_controllerSupport interactionDelegate:self config:self.streamConfig];
#if !TARGET_OS_TV
    __weak StreamFrameViewController* weakSelfForAnchor = self;
    [_streamView setOnScreenMenuAnchorChanged:^(BOOL shown, CGPoint center) {
        [weakSelfForAnchor onScreenMenuAnchorChanged:shown center:center];
    }];
#endif
    
#if TARGET_OS_TV
    // Starlight: a single Back press opens the stream menu (no double press to leave: that's in the menu)
    if (!_menuTapGestureRecognizer || !_playPauseTapGestureRecognizer) {
        _menuTapGestureRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(controllerPauseButtonPressed:)];
        _menuTapGestureRecognizer.allowedPressTypes = @[@(UIPressTypeMenu)];

        _playPauseTapGestureRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(controllerPlayPauseButtonPressed:)];
        _playPauseTapGestureRecognizer.allowedPressTypes = @[@(UIPressTypePlayPause)];
    }
    
    [self.view addGestureRecognizer:_menuTapGestureRecognizer];
    [self.view addGestureRecognizer:_playPauseTapGestureRecognizer];

#else
    _menuPressRecognizer = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(topCenterPressed:)];
    _menuPressRecognizer.minimumPressDuration = 0.2;
    _menuPressRecognizer.allowableMovement = 24;
    _menuPressRecognizer.delaysTouchesBegan = NO;
    _menuPressRecognizer.delegate = self;
    
    [self.view addGestureRecognizer:_menuPressRecognizer];
#endif
    
    _tipLabel = [[UILabel alloc] init];
    [_tipLabel setUserInteractionEnabled:NO];
    
#if TARGET_OS_TV
    [_tipLabel setText:@"Tip: Tap the Play/Pause button on the Apple TV Remote to disconnect from your PC"];
#else
    [_tipLabel setText:@"Tip: Hold the top of the screen or hold Start for the stream menu"];
#endif
    
    [_tipLabel sizeToFit];
    _tipLabel.textColor = [UIColor whiteColor];
    _tipLabel.textAlignment = NSTextAlignmentCenter;
    _tipLabel.center = CGPointMake(self.view.frame.size.width / 2, self.view.frame.size.height * 0.9);
    
    _streamMan = [[StreamManager alloc] initWithConfig:self.streamConfig
                                            renderView:_streamView
                                   connectionCallbacks:self];
    NSOperationQueue* opQueue = [[NSOperationQueue alloc] init];
    [opQueue addOperation:_streamMan];
    // Rubylight: say so when Steam (or another launcher) holds up the game
    [self startLauncherWatch];
    // Rubylight: the game's art over the stream until the game's window is in front
    [self showLaunchCurtain];
    
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applicationWillResignActive:)
                                                 name:UIApplicationWillResignActiveNotification
                                               object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(applicationDidBecomeActive:)
                                                 name: UIApplicationDidBecomeActiveNotification
                                               object: nil];
    
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(applicationDidEnterBackground:)
                                                 name: UIApplicationDidEnterBackgroundNotification
                                               object: nil];
    
#if !TARGET_OS_TV
    // A TV connecting or disconnecting (StarlightSceneDelegate)
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(externalScreensChanged:)
                                                 name:StarlightExternalDisplayDidChangeNotification
                                               object:nil];
#endif

#if 0
    // FIXME: This doesn't work reliably on iPad for some reason. Showing and hiding the keyboard
    // several times in a row will not correctly restore the state of the UIScrollView.
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(keyboardWillShow:)
                                                 name: UIKeyboardWillShowNotification
                                               object: nil];
    
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(keyboardWillHide:)
                                                 name: UIKeyboardWillHideNotification
                                               object: nil];
#endif
    
    // Only enable scroll and zoom in absolute touch mode
    if (_settings.absoluteTouchMode) {
        _scrollView = [[UIScrollView alloc] initWithFrame:self.view.frame];
#if !TARGET_OS_TV
        [_scrollView.panGestureRecognizer setMinimumNumberOfTouches:2];
#endif
        [_scrollView setShowsHorizontalScrollIndicator:NO];
        [_scrollView setShowsVerticalScrollIndicator:NO];
        [_scrollView setDelegate:self];
        [_scrollView setMaximumZoomScale:10.0f];
        
        // Add StreamView inside a UIScrollView for absolute mode
        [_scrollView addSubview:_streamView];
        [self.view addSubview:_scrollView];
    }
    else {
        // Add StreamView directly in relative mode
        [self.view addSubview:_streamView];
    }
    
#if !TARGET_OS_TV
    // Starlight: show the game's art behind the loading status (same look as the launch screen)
    _loadingBackground = [self makeLoadingBackgroundWithFrame:self.view.bounds];
    [self.view addSubview:_loadingBackground];
    
    [_spinner setActivityIndicatorViewStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.color = [UIColor whiteColor];
#endif
    
    [self.view addSubview:_stageLabel];
    [self.view addSubview:_spinner];
    [self.view addSubview:_tipLabel];
    
#if !TARGET_OS_TV
    // A TV may already be connected when the stream starts
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateExternalDisplay];
    });
#endif
}

#if !TARGET_OS_TV
// The game's art, dimmed, behind the connection progress
- (UIView*)makeLoadingBackgroundWithFrame:(CGRect)frame {
    SteamGridDBManager* sgdb = [SteamGridDBManager sharedManager];
    NSString* backgroundPath = [sgdb cachedPathForAppName:self.streamConfig.appName kind:SteamGridDBKindHero]
        ?: [sgdb cachedPathForAppName:self.streamConfig.appName kind:SteamGridDBKindGrid];
    UIImage* background = backgroundPath != nil ? [UIImage imageWithContentsOfFile:backgroundPath] : nil;
    UIView* view = [[UIView alloc] initWithFrame:frame];
    view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    view.userInteractionEnabled = NO;
    view.backgroundColor = [UIColor blackColor];
    if (background != nil) {
        UIImageView* backgroundView = [[UIImageView alloc] initWithFrame:view.bounds];
        backgroundView.image = background;
        backgroundView.contentMode = UIViewContentModeScaleAspectFill;
        backgroundView.clipsToBounds = YES;
        backgroundView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [view addSubview:backgroundView];
        
        UIView* dim = [[UIView alloc] initWithFrame:view.bounds];
        dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
        dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [view addSubview:dim];
    }
    return view;
}

#pragma mark - Handoff (Starlight)

// While streaming: the PC and game, for the user's other iPhone or iPad. Picking it up there stops
// streaming here (the game keeps running on the PC) and resumes it there.
- (void)advertiseHandoff {
    if (self.streamConfig.hostUUID == nil || self.streamConfig.appID == nil) {
        return;
    }
    StarlightHandoff* handoff = [StarlightHandoff shared];
    [handoff advertiseStreamWithHostUUID:self.streamConfig.hostUUID
                                hostName:self.streamConfig.hostName ?: @""
                                   appID:self.streamConfig.appID
                                 appUUID:self.streamConfig.appUUID
                                 appName:self.streamConfig.appName ?: @""];
    __weak StreamFrameViewController* weakSelf = self;
    handoff.onStreamContinued = ^{
        StreamFrameViewController* strongSelf = weakSelf;
        if (strongSelf == nil || strongSelf->_leavingStream) {
            return;
        }
        Log(LOG_I, @"Handoff: the stream was continued on another device, stopping it here");
        [strongSelf streamMenuAction:@"disconnect"];
    };
}

// A stream continued from another device: that device may still be letting go of the PC, so a failed
// Resume is retried for a few seconds before the error shows. YES when a retry is on its way.
- (BOOL)retryHandoffResume {
    NSDate* until = self.streamConfig.handoffRetryUntil;
    if (until == nil || [until timeIntervalSinceNow] <= 0 || _leavingStream) {
        self.streamConfig.handoffRetryUntil = nil;
        return NO;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        Log(LOG_I, @"Handoff: the PC is still busy with the other device, retrying");
        self->_stageLabel.text = @"Waiting for your other device to let go of the stream...";
        [self->_stageLabel sizeToFit];
        UIView* parent = self->_stageLabel.superview ?: self.view;
        self->_stageLabel.center = CGPointMake(parent.bounds.size.width / 2, self->_stageLabel.center.y);
        self->_streamMan = nil;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (self->_leavingStream) {
                return;
            }
            self->_streamMan = [[StreamManager alloc] initWithConfig:self.streamConfig
                                                          renderView:self->_streamView
                                                 connectionCallbacks:self];
            NSOperationQueue* opQueue = [[NSOperationQueue alloc] init];
            [opQueue addOperation:self->_streamMan];
        });
    });
    return YES;
}

#pragma mark - Reconnecting at another resolution (Starlight)

// When the stream changes screens (stream menu, TV plugged in or out): if the resolution or frame rate it
// would start with now differs, reconnect the stream (the game keeps running on the PC)
- (void)checkStreamResolution {
    if (!_connectionReady || _reconnecting || _leavingStream || _pipActive) {
        return;
    }
    StreamConfiguration* wanted = [[StreamConfiguration alloc] init];
    UIScreen* tvScreen = _externalWindow != nil ? _externalWindow.windowScene.screen : nil;
    [StreamFrameViewController applyResolutionToConfig:wanted settings:_settings tvScreen:tvScreen];
    if (wanted.width == self.streamConfig.width && wanted.height == self.streamConfig.height
        && wanted.frameRate == self.streamConfig.frameRate) {
        return;
    }
    // Only the resolution and frame rate change
    StreamConfiguration* target = [self copyOfStreamConfig];
    target.width = wanted.width;
    target.height = wanted.height;
    target.frameRate = wanted.frameRate;
    [self reconnectWithConfig:target];
}

// The fields a reconnection can change
- (StreamConfiguration*)copyOfStreamConfig {
    StreamConfiguration* copy = [[StreamConfiguration alloc] init];
    copy.width = self.streamConfig.width;
    copy.height = self.streamConfig.height;
    copy.frameRate = self.streamConfig.frameRate;
    copy.bitRate = self.streamConfig.bitRate;
    copy.useFramePacing = self.streamConfig.useFramePacing;
    copy.supportedVideoFormats = self.streamConfig.supportedVideoFormats;
    copy.multiController = self.streamConfig.multiController;
    copy.gamepadMask = self.streamConfig.gamepadMask;
    return copy;
}

// Everything from Stream Settings as if the stream started now (resolution by the TV rule)
- (StreamConfiguration*)streamConfigFromSettings {
    StreamConfiguration* target = [self copyOfStreamConfig];
    UIScreen* tvScreen = _externalWindow != nil ? _externalWindow.windowScene.screen : nil;
    [StreamFrameViewController applyResolutionToConfig:target settings:_settings tvScreen:tvScreen];
    [MainFrameViewController applyVideoSettings:_settings toConfig:target];
    target.multiController = _settings.multiController;
    target.gamepadMask = [ControllerSupport getConnectedGamepadMask:target];
    return target;
}

// The stream menu's settings, with On-Screen Gamepad as it is right now
- (NSDictionary<NSString*, id>*)streamMenuSettings {
    NSMutableDictionary* values = [[MainFrameViewController streamSettingsDictionaryForWindow:self.view.window host:self.streamConfig.hostUUID] mutableCopy];
    if (_controllerSupport != nil) {
        values[@"onScreenGamepad"] = @([_controllerSupport onScreenGamepadOn]);
    }
    return values;
}

// ControllerSupportDelegate: a controller of a known type connected; Controller Layout is now its layout
- (void)controllerLayoutChanged:(NSInteger)layout {
    NSMutableDictionary* values = [[MainFrameViewController streamSettingsDictionaryForWindow:nil] mutableCopy];
    values[@"onscreenControls"] = @(layout);
    [values removeObjectForKey:@"onScreenGamepad"];
    [MainFrameViewController saveStreamSettingsDictionary:values];
    _settings = [MainFrameViewController settingsForHost:self.streamConfig.hostUUID];
    [_streamMenu setControllerLayout:layout];
}

// ControllerSupportDelegate: On-Screen Gamepad turned on or off by itself
- (void)onScreenGamepadChanged:(BOOL)on {
    [_streamMenu setOnScreenGamepad:on];
}

// Stream Settings changed from the stream menu: Controls apply now; Video ones reconnect when asked
- (void)streamMenuSettingsChanged:(NSDictionary<NSString*, id>*)values reconnect:(BOOL)reconnect {
    [MainFrameViewController saveStreamSettingsDictionary:values host:self.streamConfig.hostUUID];
    _settings = [MainFrameViewController settingsForHost:self.streamConfig.hostUUID];
    
    self.streamConfig.swapABXYButtons = _settings.swapABXYButtons;
    [_controllerSupport setSwapABXYButtons:_settings.swapABXYButtons];
    [_streamView setOnScreenControlsSwapABXY:_settings.swapABXYButtons];
    [_streamView applyOnScreenControlsLevel:(OnScreenControlsLevel)[_settings.onscreenControls integerValue]
                              absoluteTouch:_settings.absoluteTouchMode];
    NSNumber* gamepad = values[@"onScreenGamepad"];
    if (gamepad != nil && [gamepad boolValue] != [_controllerSupport onScreenGamepadOn]) {
        [_controllerSupport setOnScreenGamepadOn:[gamepad boolValue]];
    }
    
    if (reconnect) {
        if (!_connectionReady || _reconnecting) {
            return;
        }
        [self reconnectWithConfig:[self streamConfigFromSettings]];
    }
}

- (void)reconnectWithConfig:(StreamConfiguration*)target {
    int width = target.width;
    int height = target.height;
    Log(LOG_I, @"Reconnecting the stream at %dx%d %d FPS, %d kbps (was %dx%d %d FPS, %d kbps)", width, height,
        target.frameRate, target.bitRate, self.streamConfig.width, self.streamConfig.height,
        self.streamConfig.frameRate, self.streamConfig.bitRate);
    _reconnecting = YES;
    _connectionReady = NO;
    [self hideStreamMenu];
    [self tearDownPictureInPicture];
    if (_statsUpdateTimer != nil) {
        [_statsUpdateTimer invalidate];
        _statsUpdateTimer = nil;
    }
    [self updateOverlayText:nil];
#if !TARGET_OS_TV
    [self hideStatsHUD];
#endif
    [self showReconnectOverlayForWidth:width height:height];
    
    StreamManager* oldStream = _streamMan;
    _streamMan = nil;
    [oldStream stopStreamWithCompletion:^{
        // A moment for the PC to close the old session before resuming
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (self->_leavingStream) {
                return;
            }
            // The old video layer goes; the new connection brings its own
            for (CALayer* layer in [self->_streamView.layer.sublayers copy]) {
                if ([layer isKindOfClass:[AVSampleBufferDisplayLayer class]]) {
                    [layer removeFromSuperlayer];
                }
            }
            self.streamConfig.width = width;
            self.streamConfig.height = height;
            self.streamConfig.frameRate = target.frameRate;
            self.streamConfig.bitRate = target.bitRate;
            self.streamConfig.useFramePacing = target.useFramePacing;
            self.streamConfig.supportedVideoFormats = target.supportedVideoFormats;
            self.streamConfig.multiController = target.multiController;
            self.streamConfig.gamepadMask = target.gamepadMask;
            [self->_controllerSupport setMultiController:target.multiController];
            [self->_streamView updateStreamAspectRatio:(float)width / (float)height];
            
            // From here, a failure is the new connection's: shown as usual
            self->_reconnecting = NO;
            UIApplication.sharedApplication.idleTimerDisabled = YES;
            self->_streamMan = [[StreamManager alloc] initWithConfig:self.streamConfig
                                                          renderView:self->_streamView
                                                 connectionCallbacks:self];
            NSOperationQueue* opQueue = [[NSOperationQueue alloc] init];
            [opQueue addOperation:self->_streamMan];
        });
    }];
}

// The game's art and the connection progress, where the stream will show (the TV, or the device)
- (void)showReconnectOverlayForWidth:(int)width height:(int)height {
    UIView* parent = _externalWindow != nil ? _externalWindow.rootViewController.view : self.view;
    UIView* overlay = [self makeLoadingBackgroundWithFrame:parent.bounds];
    
    UIActivityIndicatorView* spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    spinner.color = [UIColor whiteColor];
    [spinner startAnimating];
    UILabel* label = [[UILabel alloc] init];
    label.textColor = [UIColor whiteColor];
    label.textAlignment = NSTextAlignmentCenter;
    label.text = [NSString stringWithFormat:@"Reconnecting %@ at %dx%d...", self.streamConfig.appName ?: @"", width, height];
    [label sizeToFit];
    CGPoint middle = CGPointMake(CGRectGetMidX(overlay.bounds), CGRectGetMidY(overlay.bounds));
    label.center = middle;
    spinner.center = CGPointMake(middle.x, middle.y - label.frame.size.height - spinner.frame.size.height);
    UIViewAutoresizing centred = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin
        | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    label.autoresizingMask = centred;
    spinner.autoresizingMask = centred;
    [overlay addSubview:spinner];
    [overlay addSubview:label];
    
    overlay.alpha = 0;
    [parent addSubview:overlay];
    [UIView animateWithDuration:0.25 animations:^{
        overlay.alpha = 1;
    }];
    
    // The connection callbacks update and remove these, as on the first connection
    [_loadingBackground removeFromSuperview];
    _loadingBackground = overlay;
    [_stageLabel removeFromSuperview];
    _stageLabel = label;
    [_spinner removeFromSuperview];
    _spinner = spinner;
}

// Starlight: the screen may still be turning to landscape when the stream screen loads.
// Keep the video sized to the screen (on the device; the TV has its own window).
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (_externalWindow != nil || _streamView == nil) {
        return;
    }
    UIView* container = [self streamContainer];
    if (container.superview == self.view && !CGRectEqualToRect(container.frame, self.view.bounds)) {
        container.frame = self.view.bounds;
        if (_scrollView != nil && _scrollView.zoomScale == 1.0) {
            _streamView.frame = _scrollView.bounds;
        }
        [self layoutDisplayLayer];
    }
}
#endif

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
    return _streamView;
}

- (void)willMoveToParentViewController:(UIViewController *)parent {
    // Only cleanup when we're being destroyed
    if (parent == nil) {
#if !TARGET_OS_TV
        [self tearDownPictureInPicture];
        [self tearDownExternalDisplay];
#endif
        [_controllerSupport cleanup];
        [UIApplication sharedApplication].idleTimerDisabled = NO;
        [_streamMan stopStream];
        if (_inactivityTimer != nil) {
            [_inactivityTimer invalidate];
            _inactivityTimer = nil;
        }
        [[NSNotificationCenter defaultCenter] removeObserver:self];
    }
}

#if 0
- (void)keyboardWillShow:(NSNotification *)notification {
    _keyboardSize = [[[notification userInfo] objectForKey:UIKeyboardFrameBeginUserInfoKey] CGRectValue].size;

    [UIView animateWithDuration:0.3 animations:^{
        CGRect frame = self->_scrollView.frame;
        frame.size.height -= self->_keyboardSize.height;
        self->_scrollView.frame = frame;
    }];
}

-(void)keyboardWillHide:(NSNotification *)notification {
    // NOTE: UIKeyboardFrameEndUserInfoKey returns a different keyboard size
    // than UIKeyboardFrameBeginUserInfoKey, so it's unsuitable for use here
    // to undo the changes made by keyboardWillShow.
    
    [UIView animateWithDuration:0.3 animations:^{
        CGRect frame = self->_scrollView.frame;
        frame.size.height += self->_keyboardSize.height;
        self->_scrollView.frame = frame;
    }];
}
#endif

- (void)updateStatsOverlay {
#if TARGET_OS_TV
    // Apple TV: Moonlight's text overlay
    NSString* overlayText = [self->_streamMan getStatsOverlayText];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateOverlayText:overlayText];
    });
#else
    // Starlight: the numbers go to the StreamHUD (the text overlay stays for the connection warnings)
    NSDictionary<NSString*, id>* values = [self->_streamMan getStatsValues];
    
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateStatsHUD:values];
    });
#endif
}

#if TARGET_OS_TV
// Apple TV: alerts go over the stream, as in Moonlight (the iOS version also covers the second-screen page)
- (UIViewController*)alertPresenter {
    return self;
}
#endif

#if !TARGET_OS_TV

// Starlight: shows the StreamHUD with the latest numbers, with the stream (the TV's window in Second Screen,
// where it has no ✕ since it can't be touched there). On the device, the menu's ••• and the on-screen
// controller's top rows move down to make room for it.
- (void)updateStatsHUD:(NSDictionary<NSString*, id>*)values {
    if (_statsUpdateTimer == nil) {
        return;
    }
    if (_statsHUD == nil) {
        _statsHUD = [[StarlightStreamHUD alloc] init];
        __weak typeof(self) weakSelf = self;
        _statsHUD.onClose = ^{
            // Same as Hide Statistics in the stream menu
            [weakSelf streamMenuAction:@"stats"];
        };
    }
    [_overlayView setHidden:YES];
    
    UIView* parent = self.view;
    BOOL onTV = NO;
#if !TARGET_OS_TV
    if (_externalWindow != nil) {
        parent = _externalWindow.rootViewController.view;
        onTV = YES;
    }
#endif
    _statsHUD.showsClose = !onTV;
    UIView* hud = _statsHUD.view;
    if (hud.superview != parent) {
        [hud removeFromSuperview];
        hud.frame = parent.bounds;
        // Under the stream menu, so the open menu covers it
        UIView* menu = _streamMenu.viewController.view;
        if (menu != nil && menu.superview == parent) {
            [parent insertSubview:hud belowSubview:menu];
        }
        else {
            [parent addSubview:hud];
        }
    }
    [_statsHUD update:values];
    [self setStatsHUDInset:onTV ? 0 : StarlightStreamHUD.reservedHeight];
}

- (void)hideStatsHUD {
    [_statsHUD.view removeFromSuperview];
    _statsHUD = nil;
    [self setStatsHUDInset:0];
}

// The room the HUD takes at the top, for the stream menu's ••• and the on-screen controller
- (void)setStatsHUDInset:(CGFloat)inset {
    if (inset == _statsHUDInset) {
        return;
    }
    _statsHUDInset = inset;
    [[NSNotificationCenter defaultCenter] postNotificationName:@"StarlightStreamHUDInsetChanged"
                                                        object:nil
                                                      userInfo:@{ @"inset": @(inset) }];
}
#endif

- (void)updateOverlayText:(NSString*)text {
    if (_overlayView == nil) {
        _overlayView = [[UITextView alloc] init];
#if !TARGET_OS_TV
        [_overlayView setEditable:NO];
#endif
        [_overlayView setUserInteractionEnabled:NO];
        [_overlayView setSelectable:NO];
        [_overlayView setScrollEnabled:NO];
        
        // HACK: If not using stats overlay, center the text
        if (_statsUpdateTimer == nil) {
            [_overlayView setTextAlignment:NSTextAlignmentCenter];
        }
        
        [_overlayView setTextColor:[UIColor lightGrayColor]];
        [_overlayView setBackgroundColor:[UIColor blackColor]];
#if TARGET_OS_TV
        [_overlayView setFont:[UIFont systemFontOfSize:24]];
#else
        [_overlayView setFont:[UIFont systemFontOfSize:12]];
#endif
        [_overlayView setAlpha:0.5];
    }
    
    // Starlight: the overlay goes with the stream (the TV's window in Second Screen)
    UIView* parent = self.view;
#if !TARGET_OS_TV
    if (_externalWindow != nil) {
        parent = _externalWindow.rootViewController.view;
    }
#endif
    if (_overlayView.superview != parent) {
        [_overlayView removeFromSuperview];
        [parent addSubview:_overlayView];
    }
    [parent bringSubviewToFront:_overlayView];
    
    if (text != nil) {
        // We set our bounds to the maximum width in order to work around a bug where
        // sizeToFit interacts badly with the UITextView's line breaks, causing the
        // width to get smaller and smaller each time as more line breaks are inserted.
        [_overlayView setBounds:CGRectMake(0,
                                           _overlayView.frame.origin.y,
                                           parent.bounds.size.width,
                                           _overlayView.frame.size.height)];
        [_overlayView setText:text];
        [_overlayView sizeToFit];
        [_overlayView setCenter:CGPointMake(parent.bounds.size.width / 2, _overlayView.frame.size.height / 2)];
        [_overlayView setHidden:NO];
    }
    else {
        [_overlayView setHidden:YES];
    }
}

- (void) returnToMainFrame {
#if !TARGET_OS_TV
    _leavingStream = YES;
    [[StarlightHandoff shared] endStream];
    [self tearDownPictureInPicture];
    [self tearDownExternalDisplay];
#endif
    
    // Reset display mode back to default
    [self updatePreferredDisplayMode:NO];
    
    [_statsUpdateTimer invalidate];
    _statsUpdateTimer = nil;
#if TARGET_OS_TV
    _leavingStream = YES;
    [self updateOverlayText:nil];
    [self stopGuestsPolling];
    [self stopLauncherWatch];
    [self liftLaunchCurtain:NO];
#else
    [self hideStatsHUD];
    [self stopGuestsPolling];
    [self stopLauncherWatch];
    [self liftLaunchCurtain:NO];
#endif
    
    [self.navigationController popToRootViewControllerAnimated:YES];
}

// This will fire if the user opens control center or gets a low battery message
- (void)applicationWillResignActive:(NSNotification *)notification {
    if (_inactivityTimer != nil) {
        [_inactivityTimer invalidate];
    }
    
#if !TARGET_OS_TV
    // Terminate the stream if the app is inactive for 60 seconds
    Log(LOG_I, @"Starting inactivity termination timer");
    _inactivityTimer = [NSTimer scheduledTimerWithTimeInterval:60
                                                      target:self
                                                    selector:@selector(inactiveTimerExpired:)
                                                    userInfo:nil
                                                     repeats:NO];
#endif
}

- (void)inactiveTimerExpired:(NSTimer*)timer {
#if !TARGET_OS_TV
    if ([self pipKeepsStreamAlive]) {
        Log(LOG_I, @"Inactivity timer expired, but the stream is in Picture in Picture");
        _inactivityTimer = nil;
        return;
    }
#endif
    Log(LOG_I, @"Terminating stream after inactivity");

    [self returnToMainFrame];
    
    _inactivityTimer = nil;
}

- (void)applicationDidBecomeActive:(NSNotification *)notification {
    // Stop the background timer, since we're foregrounded again
    if (_inactivityTimer != nil) {
        Log(LOG_I, @"Stopping inactivity timer after becoming active again");
        [_inactivityTimer invalidate];
        _inactivityTimer = nil;
    }

#if !TARGET_OS_TV
    // Opening Starlight again (from its icon) brings the stream back full screen
    if (_pipActive) {
        if (@available(iOS 15.0, *)) {
            _pipRestoring = YES;
            [(AVPictureInPictureController*)_pipController stopPictureInPicture];
        }
    }
#endif
}

// This fires when the home button is pressed
- (void)applicationDidEnterBackground:(UIApplication *)application {
#if !TARGET_OS_TV
    // Starlight: Picture in Picture keeps the stream going in the background
    if ([self pipKeepsStreamAlive]) {
        Log(LOG_I, @"Entering background with the stream in Picture in Picture");
        return;
    }
    if ([self pipCanStartAutomatically]) {
        // The automatic start may still be on its way: give it a moment before tearing down
        Log(LOG_I, @"Entering background: waiting for Picture in Picture to start");
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if ([UIApplication sharedApplication].applicationState == UIApplicationStateBackground &&
                ![self pipKeepsStreamAlive] && !self->_leavingStream) {
                Log(LOG_I, @"Picture in Picture didn't start: terminating stream for backgrounding");
                [self terminateForBackgrounding];
            }
        });
        return;
    }
#endif
    [self terminateForBackgrounding];
}

- (void)terminateForBackgrounding {
    Log(LOG_I, @"Terminating stream immediately for backgrounding");

    if (_inactivityTimer != nil) {
        [_inactivityTimer invalidate];
        _inactivityTimer = nil;
    }
    
    [self returnToMainFrame];
}

- (void)edgeSwiped {
#if TARGET_OS_TV
    Log(LOG_I, @"User swiped to end stream");
    [self returnToMainFrame];
#endif
}

#if !TARGET_OS_TV
#pragma mark - Long press at the top centre (Starlight)

// The middle of the top of the screen, where the menu's ••• stretches out from
- (BOOL)pointInMenuPressZone:(CGPoint)point {
    CGRect bounds = self.view.bounds;
    CGFloat width = MAX(160, bounds.size.width * 0.3);
    CGFloat top = self.view.safeAreaInsets.top;
    return point.y <= top + 80 && fabs(point.x - CGRectGetMidX(bounds)) <= width / 2;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if (gestureRecognizer != _menuPressRecognizer) {
        return YES;
    }
    // With the on-screen controller, its ••• opens the menu; on a TV the menu is driven from the device's page
    if (_externalWindow != nil || [self streamMenuVisible] || [_streamView onScreenControlsVisible]) {
        return NO;
    }
    return [self pointInMenuPressZone:[touch locationInView:self.view]];
}

- (void)stopMenuPressLink {
    [_menuPressLink invalidate];
    _menuPressLink = nil;
}

- (void)topCenterPressed:(UILongPressGestureRecognizer*)recognizer {
    switch (recognizer.state) {
        case UIGestureRecognizerStateBegan:
            if ([self streamMenuVisible]) {
                return;
            }
            Log(LOG_I, @"Long press at the top of the screen");
            _menuPressStart = CACurrentMediaTime();
            [self stopMenuPressLink];
            _menuPressLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(menuPressTick)];
            [_menuPressLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
            [self streamMenuHoldProgress:0];
            break;
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed:
            if (_menuPressLink != nil) {
                // Let go before it opened: the ••• shrinks back
                [self stopMenuPressLink];
                [self streamMenuHoldCancelled];
            }
            break;
        default:
            break;
    }
}

// Same as holding Start: the ••• stretches as if pulled, then morphs into the menu
- (void)menuPressTick {
    if (self.view.window == nil) {
        [self stopMenuPressLink];
        return;
    }
    CGFloat progress = (CACurrentMediaTime() - _menuPressStart) / 0.55;
    if (progress < 1) {
        [self streamMenuHoldProgress:progress];
        return;
    }
    [self stopMenuPressLink];
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    [self showStreamMenu];
}
#endif

#pragma mark - Launch curtain (Rubylight)

// iPhone, iPad and Apple TV (Rubylight's features are on every device). Sizes for the TV's distance:
#if TARGET_OS_TV
static const CGFloat kRubyScale = 1.9;
#else
static const CGFloat kRubyScale = 1.0;
#endif

// While a game starts, its art covers the stream (instead of the desktop, store windows and splash
// screens); the PC says when the game's window is in front, needs attention, or gives up (45 s)
- (void)showLaunchCurtain {
    if (!self.streamConfig.launchCurtain || _curtainView != nil) {
        return;
    }
    _curtainStart = [NSDate date];
    _curtainSeenActive = NO;
    NSString* appName = self.streamConfig.appName ?: @"";

    UIView* curtain = [[UIView alloc] init];
    curtain.backgroundColor = [UIColor blackColor];
    curtain.translatesAutoresizingMaskIntoConstraints = NO;
    curtain.accessibilityLabel = [NSString stringWithFormat:@"Starting %@", appName];

    SteamGridDBManager* sgdb = [SteamGridDBManager sharedManager];
    NSString* heroPath = [sgdb cachedPathForAppName:appName kind:SteamGridDBKindHero]
        ?: [sgdb cachedPathForAppName:appName kind:SteamGridDBKindGrid];
    UIImage* hero = heroPath != nil ? [UIImage imageWithContentsOfFile:heroPath] : nil;
    if (hero != nil) {
        UIImageView* art = [[UIImageView alloc] initWithImage:hero];
        art.contentMode = UIViewContentModeScaleAspectFill;
        art.clipsToBounds = YES;
        art.translatesAutoresizingMaskIntoConstraints = NO;
        [curtain addSubview:art];
        [NSLayoutConstraint activateConstraints:@[
            [art.leadingAnchor constraintEqualToAnchor:curtain.leadingAnchor],
            [art.trailingAnchor constraintEqualToAnchor:curtain.trailingAnchor],
            [art.topAnchor constraintEqualToAnchor:curtain.topAnchor],
            [art.bottomAnchor constraintEqualToAnchor:curtain.bottomAnchor],
        ]];
        // Darker towards the bottom, where the status sits
        CAGradientLayer* shade = [CAGradientLayer layer];
        shade.colors = @[ (id)[UIColor colorWithWhite:0 alpha:0.15].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.75].CGColor ];
        UIView* shadeView = [[UIView alloc] init];
        shadeView.translatesAutoresizingMaskIntoConstraints = NO;
        shadeView.userInteractionEnabled = NO;
        [shadeView.layer addSublayer:shade];
        [curtain addSubview:shadeView];
        [NSLayoutConstraint activateConstraints:@[
            [shadeView.leadingAnchor constraintEqualToAnchor:curtain.leadingAnchor],
            [shadeView.trailingAnchor constraintEqualToAnchor:curtain.trailingAnchor],
            [shadeView.topAnchor constraintEqualToAnchor:curtain.topAnchor],
            [shadeView.bottomAnchor constraintEqualToAnchor:curtain.bottomAnchor],
        ]];
        shade.frame = CGRectMake(0, 0, 4000, 4000);
    }

    UIStackView* stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 14;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [curtain addSubview:stack];

    NSString* logoPath = [sgdb cachedPathForAppName:appName kind:SteamGridDBKindLogo];
    UIImage* logo = logoPath != nil ? [UIImage imageWithContentsOfFile:logoPath] : nil;
    if (logo != nil) {
        UIImageView* logoView = [[UIImageView alloc] initWithImage:logo];
        logoView.contentMode = UIViewContentModeScaleAspectFit;
        logoView.translatesAutoresizingMaskIntoConstraints = NO;
        [logoView.widthAnchor constraintLessThanOrEqualToConstant:360 * kRubyScale].active = YES;
        [logoView.heightAnchor constraintLessThanOrEqualToConstant:120 * kRubyScale].active = YES;
        [stack addArrangedSubview:logoView];
    }
    else {
        UILabel* title = [[UILabel alloc] init];
        title.text = appName;
        title.font = [UIFont systemFontOfSize:28 * kRubyScale weight:UIFontWeightBold];
        title.textColor = [UIColor whiteColor];
        title.numberOfLines = 2;
        title.textAlignment = NSTextAlignmentCenter;
        [stack addArrangedSubview:title];
    }

    UIActivityIndicatorView* spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    spinner.color = [UIColor whiteColor];
    [spinner startAnimating];
    [stack addArrangedSubview:spinner];

    _curtainStatus = [[UILabel alloc] init];
    _curtainStatus.font = [UIFont systemFontOfSize:15 * kRubyScale weight:UIFontWeightSemibold];
    _curtainStatus.textColor = [UIColor colorWithWhite:1 alpha:0.85];
    _curtainStatus.numberOfLines = 3;
    _curtainStatus.textAlignment = NSTextAlignmentCenter;
    _curtainStatus.text = [NSString stringWithFormat:@"Starting %@...", appName];
    [stack addArrangedSubview:_curtainStatus];

    // Shows the PC's screen (lifts the curtain); offered when the PC needs you, or any time by tapping
    _curtainButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_curtainButton setTitle:@"Show PC Screen" forState:UIControlStateNormal];
    _curtainButton.titleLabel.font = [UIFont systemFontOfSize:15 * kRubyScale weight:UIFontWeightSemibold];
    [_curtainButton setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    _curtainButton.backgroundColor = [UIColor whiteColor];
    _curtainButton.contentEdgeInsets = UIEdgeInsetsMake(10, 22, 10, 22);
    _curtainButton.layer.cornerRadius = 20;
    _curtainButton.hidden = YES;
#if TARGET_OS_TV
    // Chosen with the remote (it takes the focus when it shows: preferredFocusEnvironments)
    [_curtainButton addTarget:self action:@selector(curtainShowPCTapped) forControlEvents:UIControlEventPrimaryActionTriggered];
#else
    [_curtainButton addTarget:self action:@selector(curtainShowPCTapped) forControlEvents:UIControlEventTouchUpInside];
#endif
    [stack addArrangedSubview:_curtainButton];

    [NSLayoutConstraint activateConstraints:@[
        [stack.centerXAnchor constraintEqualToAnchor:curtain.centerXAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:curtain.safeAreaLayoutGuide.bottomAnchor constant:-36],
        [stack.widthAnchor constraintLessThanOrEqualToAnchor:curtain.widthAnchor multiplier:0.85],
    ]];
    _curtainView = curtain;
    [self moveCurtainToStreamScreen];

    __weak StreamFrameViewController* weakSelf = self;
    _curtainTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer* timer) {
        [weakSelf refreshLaunchCurtain];
    }];
}

// Over the stream wherever it shows: the device, or the TV (below the stream menu)
- (void)moveCurtainToStreamScreen {
    if (_curtainView == nil) {
        return;
    }
#if TARGET_OS_TV
    UIView* container = self.view;
#else
    UIView* container = _externalWindow != nil ? _externalWindow.rootViewController.view : self.view;
#endif
    if (_curtainView.superview == container) {
        // Stay above the stream (it can be added again, e.g. on the TV) but below the stream menu
        UIView* menu = _streamMenu.viewController.view;
        [container bringSubviewToFront:_curtainView];
        if (menu != nil && menu.superview == container) {
            [container bringSubviewToFront:menu];
        }
        if (_launcherBanner != nil && _launcherBanner.superview == container) {
            [container bringSubviewToFront:_launcherBanner];
        }
        return;
    }
    [_curtainView removeFromSuperview];
    UIView* menu = _streamMenu.viewController.view;
    if (menu != nil && menu.superview == container) {
        [container insertSubview:_curtainView belowSubview:menu];
    }
    else {
        [container addSubview:_curtainView];
    }
    [NSLayoutConstraint activateConstraints:@[
        [_curtainView.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [_curtainView.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [_curtainView.topAnchor constraintEqualToAnchor:container.topAnchor],
        [_curtainView.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
    ]];
}

- (void)refreshLaunchCurtain {
    if (_curtainView == nil) {
        [_curtainTimer invalidate];
        _curtainTimer = nil;
        return;
    }
    [self moveCurtainToStreamScreen];
    // Never longer than the PC's own 45 s limit (plus a little), nor 10 s of silence once the picture is there
    if (-[_curtainStart timeIntervalSinceNow] > 50 ||
        (_curtainFirstFrame != nil && -[(_curtainLastAnswer ?: _curtainFirstFrame) timeIntervalSinceNow] > 10)) {
        [self liftLaunchCurtain:YES];
        return;
    }
    // When the PC needs you (sign in, update, Windows' prompt), say so, then show its screen
    if (_curtainAttentionSince != nil && -[_curtainAttentionSince timeIntervalSinceNow] > 4) {
        [self liftLaunchCurtain:YES];
        return;
    }
    if (_curtainRequestInFlight) {
        return;
    }
    _curtainRequestInFlight = YES;
    HttpManager* hMan = [self streamHttpManager];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSInteger code = 0;
        NSDictionary* state = [hMan nativeRequest:@"GET" path:@"/session/curtain" body:nil timeout:3 statusCode:&code errorMessage:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_curtainRequestInFlight = NO;
            if (self->_curtainView == nil) {
                return;
            }
            if (code == 404) {
                // The PC turned the curtain off
                [self liftLaunchCurtain:YES];
                return;
            }
            if (code != 200 || state == nil) {
                return;
            }
            self->_curtainLastAnswer = [NSDate date];
            [self applyCurtainState:state];
        });
    });
}

- (void)applyCurtainState:(NSDictionary*)state {
    BOOL active = [state[@"active"] boolValue];
    NSString* phase = [state[@"phase"] isKindOfClass:[NSString class]] ? state[@"phase"] : @"ready";
    if (active) {
        _curtainSeenActive = YES;
    }
    NSSet* known = [NSSet setWithArray:@[ @"preparing", @"starting_app", @"waiting_window", @"focusing_window", @"attention_needed" ]];
    BOOL up = active && [known containsObject:phase];
    if (!up) {
        // Before the launch reaches the PC, an answer can still say "nothing to wait for": only
        // believe it after the curtain was up, or once the picture has been there a moment
        if (_curtainSeenActive || (_curtainFirstFrame != nil && -[_curtainFirstFrame timeIntervalSinceNow] > 2)) {
            NSString* reason = [state[@"reason"] isKindOfClass:[NSString class]] ? state[@"reason"] : nil;
            if (([phase isEqualToString:@"timed_out"] || [phase isEqualToString:@"failed"]) && reason.length > 0) {
                [self showLauncherNote:reason];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    if (self->_launcherTimer == nil) {
                        [self showLauncherNote:nil];
                    }
                });
            }
            Log(LOG_I, @"Launch curtain: %@, lifting", phase);
            [self liftLaunchCurtain:YES];
        }
        return;
    }
    NSString* appName = self.streamConfig.appName ?: @"the game";
    NSString* text;
    if ([phase isEqualToString:@"preparing"]) {
        text = @"Getting your PC ready...";
    }
    else if ([phase isEqualToString:@"starting_app"]) {
        text = [NSString stringWithFormat:@"Starting %@...", appName];
    }
    else if ([phase isEqualToString:@"waiting_window"]) {
        text = [NSString stringWithFormat:@"Waiting for %@ to open...", appName];
    }
    else if ([phase isEqualToString:@"focusing_window"]) {
        text = [NSString stringWithFormat:@"Bringing %@ to the front...", appName];
    }
    else {
        NSDictionary* prompt = [state[@"prompt"] isKindOfClass:[NSDictionary class]] ? state[@"prompt"] : @{};
        NSDictionary* names = @{ @"steam": @"Steam", @"epic": @"Epic Games", @"ea": @"EA app", @"ubisoft": @"Ubisoft Connect",
                                 @"xbox": @"Xbox app", @"battlenet": @"Battle.net", @"gog": @"GOG Galaxy", @"riot": @"Riot Client",
                                 @"windows": @"Windows" };
        NSString* key = [prompt[@"launcher"] isKindOfClass:[NSString class]] ? prompt[@"launcher"] : @"";
        NSString* launcher = names[key] ?: @"The launcher";
        NSString* kind = [prompt[@"kind"] isKindOfClass:[NSString class]] ? prompt[@"kind"] : @"prompt";
        NSString* title = [prompt[@"window_title"] isKindOfClass:[NSString class]] ? prompt[@"window_title"] : @"";
        if ([kind isEqualToString:@"update"]) {
            text = [NSString stringWithFormat:@"%@ is updating before the game starts", launcher];
        }
        else if ([kind isEqualToString:@"sign_in"]) {
            text = [NSString stringWithFormat:@"%@ is asking you to sign in", launcher];
        }
        else if ([kind isEqualToString:@"uac"]) {
            text = @"Windows is asking for permission on the PC";
        }
        else {
            text = [NSString stringWithFormat:@"%@ is waiting for you", launcher];
        }
        if (title.length > 0) {
            text = [NSString stringWithFormat:@"%@\n%@", text, title];
        }
        if (_curtainAttentionSince == nil) {
            _curtainAttentionSince = [NSDate date];
            Log(LOG_I, @"Launch curtain: the PC needs attention (%@ %@)", key, kind);
        }
    }
    if ([phase isEqualToString:@"attention_needed"] == NO) {
        _curtainAttentionSince = nil;
    }
    _curtainStatus.text = text;
    _curtainButton.hidden = !([phase isEqualToString:@"attention_needed"] || [state[@"dismissible"] boolValue]);
#if TARGET_OS_TV
    [self setNeedsFocusUpdate];
    [self updateFocusIfNeeded];
#endif
}

- (void)curtainShowPCTapped {
    // Tell the PC too, so it stops waiting for the game's window
    HttpManager* hMan = [self streamHttpManager];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSInteger code = 0;
        [hMan nativeRequest:@"POST" path:@"/session/curtain/dismiss" body:@{} timeout:4 statusCode:&code errorMessage:nil];
    });
    [self liftLaunchCurtain:YES];
}

- (void)liftLaunchCurtain:(BOOL)animated {
    [_curtainTimer invalidate];
    _curtainTimer = nil;
    _curtainAttentionSince = nil;
    UIView* curtain = _curtainView;
    _curtainView = nil;
    if (curtain == nil) {
        return;
    }
    if (!animated) {
        [curtain removeFromSuperview];
        return;
    }
    [UIView animateWithDuration:0.45 animations:^{ curtain.alpha = 0; } completion:^(BOOL finished) {
        [curtain removeFromSuperview];
    }];
}

#pragma mark - Launcher notice (Rubylight)

// While the game hasn't shown up (up to 10 minutes after the launch), the PC may say a launcher
// is in the way: Steam updating, asking to sign in, or another window waiting
- (void)startLauncherWatch {
    if (!self.streamConfig.nativeLauncher || _launcherTimer != nil) {
        return;
    }
    _launcherWatchUntil = [NSDate dateWithTimeIntervalSinceNow:600];
    __weak StreamFrameViewController* weakSelf = self;
    _launcherTimer = [NSTimer scheduledTimerWithTimeInterval:2.5 repeats:YES block:^(NSTimer* timer) {
        [weakSelf refreshLauncherNote];
    }];
}

- (void)stopLauncherWatch {
    [_launcherTimer invalidate];
    _launcherTimer = nil;
    [self showLauncherNote:nil];
}

- (void)refreshLauncherNote {
    if (_launcherRequestInFlight) {
        return;
    }
    if ([_launcherWatchUntil timeIntervalSinceNow] < 0) {
        [self stopLauncherWatch];
        return;
    }
    _launcherRequestInFlight = YES;
    HttpManager* hMan = [self streamHttpManager];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSInteger code = 0;
        NSDictionary* session = [hMan nativeRequest:@"GET" path:@"/session" body:nil timeout:4 statusCode:&code errorMessage:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_launcherRequestInFlight = NO;
            if (self->_launcherTimer == nil || code != 200 || session == nil) {
                if (code == 404) {
                    [self stopLauncherWatch];
                }
                return;
            }
            NSDictionary* note = [session[@"launcher"] isKindOfClass:[NSDictionary class]] ? session[@"launcher"] : nil;
            if (note != nil) {
                self->_launcherNoteShown = YES;
                [self showLauncherNote:[self launcherNoteText:note]];
            }
            else if (self->_launcherNoteShown) {
                // The game showed up (or the launcher window closed): done watching
                [self stopLauncherWatch];
            }
        });
    });
}

- (NSString*)launcherNoteText:(NSDictionary*)note {
    NSDictionary* names = @{ @"steam": @"Steam", @"epic": @"Epic Games", @"ea": @"EA app", @"ubisoft": @"Ubisoft Connect" };
    NSString* key = [note[@"launcher"] isKindOfClass:[NSString class]] ? note[@"launcher"] : @"";
    NSString* launcher = names[key] ?: (key.length > 0 ? key : @"The launcher");
    NSString* kind = [note[@"kind"] isKindOfClass:[NSString class]] ? note[@"kind"] : @"prompt";
    NSString* title = [note[@"window_title"] isKindOfClass:[NSString class]] ? note[@"window_title"] : @"";
    NSString* line;
    if ([kind isEqualToString:@"update"]) {
        line = [NSString stringWithFormat:@"%@ is updating or installing before the game starts", launcher];
    }
    else if ([kind isEqualToString:@"sign_in"]) {
        line = [NSString stringWithFormat:@"%@ is asking you to sign in", launcher];
    }
    else {
        line = [NSString stringWithFormat:@"%@ is waiting for you", launcher];
    }
    return title.length > 0 ? [NSString stringWithFormat:@"%@\n%@", line, title] : line;
}

// The note: on the start screen while connecting, as a banner at the top once the stream shows
- (void)showLauncherNote:(NSString*)text {
    if (text == nil) {
        if (_launcherBanner != nil) {
            UIView* banner = _launcherBanner;
            _launcherBanner = nil;
            [UIView animateWithDuration:0.3 animations:^{ banner.alpha = 0; } completion:^(BOOL finished) { [banner removeFromSuperview]; }];
        }
        return;
    }
    if (!_connectionReady && _stageLabel.superview != nil) {
        _stageLabel.numberOfLines = 0;
        [_stageLabel setText:text];
        [_stageLabel sizeToFit];
        _stageLabel.center = CGPointMake(self.view.frame.size.width / 2, self.view.frame.size.height / 2);
        return;
    }
#if TARGET_OS_TV
    UIView* container = self.view;
#else
    UIView* container = _externalWindow != nil ? _externalWindow.rootViewController.view : self.view;
#endif
    if (_launcherBanner == nil || _launcherBanner.superview != container) {
        [_launcherBanner removeFromSuperview];
#if TARGET_OS_TV
        _launcherBanner = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
#else
        _launcherBanner = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
#endif
        _launcherBanner.layer.cornerRadius = 18;
        _launcherBanner.clipsToBounds = YES;
        _launcherBanner.userInteractionEnabled = NO;
        UILabel* label = [[UILabel alloc] init];
        label.tag = 1;
        label.numberOfLines = 2;
        label.textAlignment = NSTextAlignmentCenter;
        label.textColor = [UIColor whiteColor];
        label.font = [UIFont systemFontOfSize:14 * kRubyScale weight:UIFontWeightSemibold];
        label.translatesAutoresizingMaskIntoConstraints = NO;
        [_launcherBanner.contentView addSubview:label];
        _launcherBanner.translatesAutoresizingMaskIntoConstraints = NO;
        [container addSubview:_launcherBanner];
        [NSLayoutConstraint activateConstraints:@[
            [label.leadingAnchor constraintEqualToAnchor:_launcherBanner.contentView.leadingAnchor constant:16],
            [label.trailingAnchor constraintEqualToAnchor:_launcherBanner.contentView.trailingAnchor constant:-16],
            [label.topAnchor constraintEqualToAnchor:_launcherBanner.contentView.topAnchor constant:10],
            [label.bottomAnchor constraintEqualToAnchor:_launcherBanner.contentView.bottomAnchor constant:-10],
            [_launcherBanner.centerXAnchor constraintEqualToAnchor:container.centerXAnchor],
            [_launcherBanner.topAnchor constraintEqualToAnchor:container.safeAreaLayoutGuide.topAnchor constant:12],
            [_launcherBanner.widthAnchor constraintLessThanOrEqualToAnchor:container.widthAnchor multiplier:0.8],
        ]];
        _launcherBanner.alpha = 0;
        [UIView animateWithDuration:0.3 animations:^{ self->_launcherBanner.alpha = 1; }];
    }
    UILabel* label = [_launcherBanner.contentView viewWithTag:1];
    label.text = text;
}

#pragma mark - Guests (Rubylight)

- (HttpManager*)streamHttpManager {
    return [[HttpManager alloc] initWithAddress:self.streamConfig.host httpsPort:self.streamConfig.httpsPort
                                     serverCert:self.streamConfig.serverCert];
}

// Every 2 s while this device streams a game on a Rubylight PC that offers guests
- (void)startGuestsPolling {
    if (!self.streamConfig.nativeGuests || _guestsTimer != nil) {
        return;
    }
    __weak StreamFrameViewController* weakSelf = self;
    _guestsTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer* timer) {
        [weakSelf refreshGuests];
    }];
    [self refreshGuests];
}

- (void)stopGuestsPolling {
    [_guestsTimer invalidate];
    _guestsTimer = nil;
}

- (void)refreshGuests {
    if (_guestsRequestInFlight || !_connectionReady) {
        return;
    }
    _guestsRequestInFlight = YES;
    HttpManager* hMan = [self streamHttpManager];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSInteger code = 0;
        NSDictionary* info = [hMan nativeRequest:@"GET" path:@"/session/guests" body:nil timeout:4 statusCode:&code errorMessage:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_guestsRequestInFlight = NO;
            if (code != 200 || info == nil || self->_guestsTimer == nil) {
                if (code == 404) {
                    [self stopGuestsPolling];
                }
                return;
            }
#if TARGET_OS_TV
            [self prepareTVMenu];
            if ([info[@"waiting"] isKindOfClass:[NSArray class]] && [info[@"waiting"] count] > 0) {
                // A request opens the menu (on Guests): above the curtain and everything else
                [self.view bringSubviewToFront:self->_tvMenu.viewController.view];
            }
#else
            // A request opens the menu: make sure it's on the screen you're looking at
            if (![self streamMenuVisible] && [info[@"waiting"] isKindOfClass:[NSArray class]] && [info[@"waiting"] count] > 0) {
                [self prepareStreamMenuOn:[self streamMenuHost]];
            }
            if (self->_streamMenu == nil) {
                [self prepareStreamMenuOn:[self streamMenuHost]];
            }
#endif
            [self->_streamMenu setGuests:info];
        });
    });
}

- (void)guestAction:(NSString*)action guest:(NSString*)guestId permission:(NSString*)permission {
    NSString* path = [NSString stringWithFormat:@"/session/guests/%@", action];
    NSMutableDictionary* body = [NSMutableDictionary dictionary];
    // Guest ids are numbers on the wire when they look like numbers
    NSScanner* scanner = [NSScanner scannerWithString:guestId];
    long long numeric = 0;
    if ([scanner scanLongLong:&numeric] && scanner.isAtEnd) {
        body[@"id"] = @(numeric);
    }
    else {
        body[@"id"] = guestId;
    }
    if (permission.length > 0) {
        body[@"permission"] = permission;
    }
    Log(LOG_I, @"Guests: %@ %@ %@", action, guestId, permission);
    HttpManager* hMan = [self streamHttpManager];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSInteger code = 0;
        NSString* message = nil;
        NSDictionary* info = [hMan nativeRequest:@"POST" path:path body:body timeout:6 statusCode:&code errorMessage:&message];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (code >= 200 && code < 300 && info != nil) {
                [self->_streamMenu setGuests:info];
            }
            else {
                Log(LOG_W, @"Guest action %@ failed (%ld): %@", action, (long)code, message ?: @"no answer");
                UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"Couldn't Do That"
                                                                               message:message.length > 0 ? message : @"The PC didn't answer. Try again."
                                                                        preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                [[self alertPresenter] presentViewController:alert animated:YES completion:nil];
            }
        });
    });
}

#if !TARGET_OS_TV
- (void)streamMenuRequested {
    if ([self streamMenuVisible]) {
        [self hideStreamMenu];
    }
    else {
        [self showStreamMenu];
    }
}

// Open: the game blurs behind the menu (in the menu itself), the on-screen controller fades away and
// the DualSense's triggers go back to normal; closed, they all come back
- (void)streamMenuOpenChanged:(BOOL)open {
    [_streamView setOnScreenControlsFaded:open];
    [_controllerSupport setAdaptiveTriggersSuspended:open];
    if (open) {
        [self quickSuspendMenuOpened];
    }
    else {
        [self quickSuspendMenuClosed];
    }
}
#endif

#pragma mark - Quick Suspend (Rubylight)

// Plain English for why the PC won't suspend (Rubylight's message when it sends one)
- (NSString*)quickSuspendReasonText:(NSDictionary*)info {
    NSString* message = [info[@"message"] isKindOfClass:[NSString class]] ? info[@"message"] : nil;
    if (message.length > 0) {
        return message;
    }
    NSString* reason = [info[@"reason"] isKindOfClass:[NSString class]] ? info[@"reason"] : @"";
    NSDictionary* texts = @{
        @"anti_cheat_detected": @"Not with anti-cheat running",
        @"guests_active": @"Not while guests are playing",
        @"coop_session": @"Not in a co-op session",
        @"disabled_for_app": @"Turned off for this game on the PC",
        @"no_owned_process": @"The PC didn't start this game, so it can't suspend it",
        @"protected_process": @"The game runs as a protected process",
        @"denylisted_process": @"The PC never suspends this game",
        @"not_owner": @"Only the device that started the game can suspend it",
        @"session_busy": @"The PC is busy, try again in a moment",
        @"no_session": @"No game to suspend",
    };
    return texts[reason] ?: @"The PC can't suspend this game right now";
}

// The button in ••• follows what the PC says: Quick Suspend, Suspended, or greyed with the reason
- (void)applyQuickSuspendStatus:(NSDictionary*)info {
    NSString* state = [info[@"state"] isKindOfClass:[NSString class]] ? info[@"state"] : @"";
    if ([state isEqualToString:@"suspended"] || [state isEqualToString:@"resuming"]) {
        _quickSuspended = [state isEqualToString:@"suspended"];
        [_streamMenu setQuickSuspend:@{ @"visible": @YES, @"enabled": @NO,
                                        @"title": _quickSuspended ? @"Suspended" : @"Resuming…" }];
    }
    else if ([state isEqualToString:@"ready"]) {
        _quickSuspended = NO;
        [_streamMenu setQuickSuspend:@{ @"visible": @YES, @"enabled": @YES, @"title": @"Quick Suspend" }];
    }
    else {
        // unavailable, or refused (the state is unchanged, so not suspended by this request): no button
        if (![state isEqualToString:@"refused"]) {
            _quickSuspended = NO;
        }
        [_streamMenu setQuickSuspend:@{ @"visible": @NO }];
    }
}

- (void)quickSuspendRequest:(NSString*)method path:(NSString*)path completion:(void (^)(NSDictionary* info, NSInteger code))completion {
    HttpManager* hMan = [self streamHttpManager];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSInteger code = 0;
        NSDictionary* info = [hMan nativeRequest:method path:path body:([method isEqualToString:@"POST"] ? @{} : nil)
                                         timeout:6 statusCode:&code errorMessage:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(info, code);
        });
    });
}

// Opening ••• asks the PC how the game stands; with Quick Suspend on in Settings, it suspends it
- (void)quickSuspendMenuOpened {
    if (!self.streamConfig.nativeQuickSuspend || _streamMenu == nil) {
        [_streamMenu setQuickSuspend:@{ @"visible": @NO }];
        return;
    }
    NSUInteger session = ++_quickSuspendMenuSession;
    BOOL automatic = [[NSUserDefaults standardUserDefaults] boolForKey:@"StarlightQuickSuspendAuto"];
    [self quickSuspendRequest:@"GET" path:@"/session/suspend" completion:^(NSDictionary* info, NSInteger code) {
        if (session != self->_quickSuspendMenuSession || ![self streamMenuVisible]) {
            return;
        }
        if (code != 200 || info == nil) {
            [self->_streamMenu setQuickSuspend:@{ @"visible": @NO }];
            return;
        }
        [self applyQuickSuspendStatus:info];
        NSString* state = info[@"state"];
        if (automatic && [state isEqual:@"ready"]) {
            Log(LOG_I, @"Quick Suspend: suspending as the menu opens");
            [self quickSuspendNow];
        }
        else if (automatic && ![state isEqual:@"suspended"] && ![state isEqual:@"resuming"]) {
            // The menu opens as usual; a card says why the game keeps running
            Log(LOG_I, @"Quick Suspend: not suspending (%@)", info[@"reason"]);
            [self->_streamMenu showNotice:[NSString stringWithFormat:@"Game not suspended: %@", [self quickSuspendReasonText:info]]];
        }
    }];
}

- (void)quickSuspendNow {
    if (_quickSuspendBusy) {
        return;
    }
    _quickSuspendBusy = YES;
    [_streamMenu setQuickSuspend:@{ @"visible": @YES, @"enabled": @NO, @"title": @"Suspending…" }];
    NSUInteger session = _quickSuspendMenuSession;
    [self quickSuspendRequest:@"POST" path:@"/session/suspend" completion:^(NSDictionary* info, NSInteger code) {
        self->_quickSuspendBusy = NO;
        if (info == nil) {
            info = @{ @"state": @"refused", @"reason": code == 403 ? @"not_owner" : @"" };
        }
        Log(LOG_I, @"Quick Suspend: suspend answered %ld %@ %@", (long)code, info[@"state"], info[@"reason"]);
        BOOL suspended = [info[@"state"] isEqual:@"suspended"];
        if (suspended) {
            self->_quickSuspended = YES;
        }
        if (session != self->_quickSuspendMenuSession || ![self streamMenuVisible]) {
            // The menu closed meanwhile: back to the game
            if (suspended) {
                [self quickResume];
            }
            return;
        }
        [self applyQuickSuspendStatus:info];
        if (!suspended) {
            [self->_streamMenu showNotice:[NSString stringWithFormat:@"Game not suspended: %@", [self quickSuspendReasonText:info]]];
        }
    }];
}

// Back from the menu to the game: a game suspended from here (or already suspended) carries on.
// Stop Streaming, Quit and the stream ending otherwise leave it as it is.
- (void)quickSuspendMenuClosed {
    _quickSuspendMenuSession++;
    if (!self.streamConfig.nativeQuickSuspend || !_quickSuspended || _leavingStream) {
        return;
    }
    [self quickResume];
}

- (void)quickResume {
    _quickSuspended = NO;
    Log(LOG_I, @"Quick Suspend: resuming the game");
    [self quickSuspendRequest:@"POST" path:@"/session/resume" completion:^(NSDictionary* info, NSInteger code) {
        Log(LOG_I, @"Quick Suspend: resume answered %ld %@", (long)code, info[@"state"]);
    }];
}

#if !TARGET_OS_TV
#pragma mark - Stream menu (Starlight)

- (BOOL)streamMenuVisible {
    return _streamMenu.isOpen;
}

- (void)streamMenuNavigate:(NSString*)action {
    [_streamMenu navigate:action];
}

// The menu lives for the whole stream (closed it's the ••• button): create it once, refresh what it
// shows, and put it in the given view controller (the device, the TV, or the second-screen page)
- (void)prepareStreamMenuOn:(UIViewController*)host {
    if (_streamMenu == nil) {
        _streamMenu = [[StarlightStreamMenu alloc] initWithGameName:self.streamConfig.appName ?: @"Game"
                                                       statsVisible:(_statsUpdateTimer != nil)];
        __weak StreamFrameViewController* weakSelf = self;
        _streamMenu.onAction = ^(NSString* action) {
            [weakSelf streamMenuAction:action];
        };
        _streamMenu.onSettings = ^(NSDictionary<NSString*, id>* values, BOOL reconnect) {
            [weakSelf streamMenuSettingsChanged:values reconnect:reconnect];
        };
        _streamMenu.onGuestAction = ^(NSString* action, NSString* guestId, NSString* permission) {
            [weakSelf guestAction:action guest:guestId permission:permission];
        };
        _streamMenu.onOpenChanged = ^(BOOL open) {
            [weakSelf streamMenuOpenChanged:open];
        };
    }
    [_streamMenu setStatsVisible:(_statsUpdateTimer != nil)];
    [_streamMenu setPictureInPictureAvailable:[self pipCanStartManually]];
    [_streamMenu setDisplayOption:[self displayMenuOption]];
    [_streamMenu setStreamSettings:[self streamMenuSettings]];
    
    UIViewController* menuVC = _streamMenu.viewController;
    if (menuVC.parentViewController != host) {
        if (menuVC.parentViewController != nil) {
            [menuVC willMoveToParentViewController:nil];
            [menuVC.view removeFromSuperview];
            [menuVC removeFromParentViewController];
        }
        [host addChildViewController:menuVC];
        menuVC.view.frame = host.view.bounds;
        menuVC.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [host.view addSubview:menuVC.view];
        [menuVC didMoveToParentViewController:host];
    }
    else {
        [host.view bringSubviewToFront:menuVC.view];
    }
    [self applyMenuAnchor];
}

// With the on-screen controller, the menu's ••• ball is the button in the middle of its centre row: always
// shown there, it opens into the menu and the menu closes back into it
- (void)onScreenMenuAnchorChanged:(BOOL)shown center:(CGPoint)center {
    _menuAnchorShown = shown;
    _menuAnchor = center;
    [self applyMenuAnchor];
}

- (void)applyMenuAnchor {
    if (_streamMenu == nil) {
        return;
    }
    UIViewController* menuVC = _streamMenu.viewController;
    if (_menuAnchorShown && _externalWindow == nil && menuVC.parentViewController == self) {
        CGPoint point = [_streamView convertPoint:_menuAnchor toView:menuVC.view];
        [_streamMenu pinButtonAt:point];
    }
    else {
        [_streamMenu unpinButton];
    }
}

// With the stream on a TV the menu opens there, where you're looking (and you drive it with the controller);
// a tap on the device's artwork opens it on the device instead
- (UIViewController*)streamMenuHost {
    return _menuOnDevice && _companionVC != nil ? _companionVC
        : (_externalWindow != nil ? _externalWindow.rootViewController : self);
}

- (void)showStreamMenu {
    if ([self streamMenuVisible]) {
        return;
    }
    UIViewController* host = [self streamMenuHost];
    _menuOnDevice = NO;
    [self prepareStreamMenuOn:host];
    [_streamMenu open];
}

// Holding Start: the ••• button stretches open as if pulled from the edge, then morphs into the menu
- (void)streamMenuHoldProgress:(CGFloat)progress {
    if ([self streamMenuVisible]) {
        return;
    }
    UIViewController* host = [self streamMenuHost];
    if (_streamMenu == nil || _streamMenu.viewController.parentViewController != host) {
        [self prepareStreamMenuOn:host];
    }
    [_streamMenu holdProgress:progress];
}

- (void)streamMenuHoldCancelled {
    if (![self streamMenuVisible]) {
        [_streamMenu holdCancelled];
    }
}

// Alerts go over the second-screen page when it's showing
- (UIViewController*)alertPresenter {
    UIViewController* presenter = self;
    while (presenter.presentedViewController != nil && !presenter.presentedViewController.isBeingDismissed) {
        presenter = presenter.presentedViewController;
    }
    return presenter;
}

- (void)hideStreamMenu {
    if (![self streamMenuVisible]) {
        return;
    }
    // The panel shrinks back into the ••• button
    [_streamMenu close];
    // Opened on the TV or the second-screen page: come back to the device once the animation is done
    UIViewController* menuVC = _streamMenu.viewController;
    if (menuVC.parentViewController != self) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (self->_streamMenu != nil && !self->_streamMenu.isOpen && menuVC.parentViewController != self) {
                [self prepareStreamMenuOn:self];
            }
        });
    }
}

- (void)streamMenuAction:(NSString*)action {
    if ([action isEqualToString:@"resume"]) {
        [self hideStreamMenu];
    }
    else if ([action isEqualToString:@"keyboard"]) {
        [self hideStreamMenu];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self->_streamView toggleKeyboard];
        });
    }
    else if ([action isEqualToString:@"stats"]) {
        if (_statsUpdateTimer != nil) {
            [_statsUpdateTimer invalidate];
            _statsUpdateTimer = nil;
            [self updateOverlayText:nil];
            [self hideStatsHUD];
        }
        else {
            _statsUpdateTimer = [NSTimer scheduledTimerWithTimeInterval:1.0f
                                                                 target:self
                                                               selector:@selector(updateStatsOverlay)
                                                               userInfo:nil
                                                                repeats:YES];
            [self updateStatsOverlay];
        }
        [_streamMenu setStatsVisible:(_statsUpdateTimer != nil)];
    }
    else if ([action isEqualToString:@"pip"]) {
        [self hideStreamMenu];
        [self startPictureInPicture];
    }
    else if ([action isEqualToString:@"display"]) {
        // Switch between the TV only and mirroring for the rest of this stream
        [self hideStreamMenu];
        _externalOverride = _externalWindow != nil ? 2 : 1;
        [self updateExternalDisplay];
    }
    else if ([action isEqualToString:@"quickSuspend"]) {
        [self quickSuspendNow];
    }
    else if ([action isEqualToString:@"disconnect"]) {
        // A suspended game stays suspended
        _leavingStream = YES;
        [self hideStreamMenu];
        [self returnToMainFrame];
    }
    else if ([action isEqualToString:@"quit"]) {
        _leavingStream = YES;
        [self hideStreamMenu];
        // The main screen sends the quit request once the stream has closed
        UIViewController* root = self.navigationController.viewControllers.firstObject;
        if ([root isKindOfClass:[MainFrameViewController class]]) {
            [(MainFrameViewController*)root quitAppAfterStreamOnHostAddress:self.streamConfig.host];
        }
        [self returnToMainFrame];
    }
}
#endif

#if TARGET_OS_TV
#pragma mark - Stream menu on Apple TV (Starlight)

// Ready once connected: over the stream, transparent and out of the way until opened
- (void)prepareTVMenu {
    if (_tvMenu != nil) {
        return;
    }
    _tvMenu = [[StarlightTVStreamMenu alloc] initWithGameName:self.streamConfig.appName ?: @""
                                                 statsVisible:(_statsUpdateTimer != nil)];
    __weak StreamFrameViewController* weakSelf = self;
    _tvMenu.onAction = ^(NSString* action) {
        [weakSelf tvMenuAction:action];
    };
    _tvMenu.onOpenChanged = ^(BOOL open) {
        StreamFrameViewController* strongSelf = weakSelf;
        if (strongSelf == nil) {
            return;
        }
        // Open: the remote and controllers drive the menu (nothing reaches the PC); closed: back to the game
        strongSelf.controllerUserInteractionEnabled = open;
        [strongSelf setNeedsFocusUpdate];
        [strongSelf updateFocusIfNeeded];
        // Rubylight's Quick Suspend: the PC is asked as the menu opens, and the game resumes as it closes
        if (open) {
            [strongSelf quickSuspendMenuOpened];
        }
        else {
            [strongSelf quickSuspendMenuClosed];
        }
    };
    _tvMenu.onGuestAction = ^(NSString* action, NSString* guestId, NSString* permission) {
        [weakSelf guestAction:action guest:guestId permission:permission];
    };
    _streamMenu = _tvMenu;
    UIViewController* menu = _tvMenu.viewController;
    [self addChildViewController:menu];
    menu.view.frame = self.view.bounds;
    menu.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:menu.view];
    [menu didMoveToParentViewController:self];
}

- (void)openTVMenu {
    if (_tvMenu == nil) {
        // Still connecting: Back leaves, as before the stream started
        [self returnToMainFrame];
        return;
    }
    [self.view bringSubviewToFront:_tvMenu.viewController.view];
    [_tvMenu open];
}

- (NSArray<id<UIFocusEnvironment>>*)preferredFocusEnvironments {
    if (_tvMenu != nil && _tvMenu.isOpen) {
        return @[_tvMenu.viewController];
    }
    // Rubylight's curtain: Show PC Screen, when the PC needs you
    if (_curtainView != nil && _curtainButton != nil && !_curtainButton.hidden) {
        return @[_curtainButton];
    }
    return [super preferredFocusEnvironments];
}

// Where alerts show (a guest action that failed)
- (UIViewController*)alertPresenter {
    return self;
}

- (void)tvToggleStats {
    if (_statsUpdateTimer != nil) {
        [_statsUpdateTimer invalidate];
        _statsUpdateTimer = nil;
        [self updateOverlayText:nil];
    }
    else {
        _statsUpdateTimer = [NSTimer scheduledTimerWithTimeInterval:1.0f
                                                             target:self
                                                           selector:@selector(updateStatsOverlay)
                                                           userInfo:nil
                                                            repeats:YES];
        [self updateStatsOverlay];
    }
    [_tvMenu setStatsVisible:(_statsUpdateTimer != nil)];
}

- (void)tvMenuAction:(NSString*)action {
    if ([action isEqualToString:@"keyboard"]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self->_streamView toggleKeyboard];
        });
    }
    else if ([action isEqualToString:@"stats"]) {
        [self tvToggleStats];
    }
    else if ([action isEqualToString:@"controls"]) {
        // Saved in Settings › Starlight's keys: apply what doesn't need a reconnection
        _settings = [[[DataManager alloc] init] getSettings];
        self.streamConfig.swapABXYButtons = _settings.swapABXYButtons;
        [_controllerSupport setSwapABXYButtons:_settings.swapABXYButtons];
    }
    else if ([action isEqualToString:@"reconnect"]) {
        [self tvReconnect];
    }
    else if ([action isEqualToString:@"quickSuspend"]) {
        [self quickSuspendNow];
    }
    else if ([action isEqualToString:@"disconnect"]) {
        [self returnToMainFrame];
    }
    else if ([action isEqualToString:@"quit"]) {
        // The main screen sends the quit request once the stream has closed
        UIViewController* root = self.navigationController.viewControllers.firstObject;
        if ([root isKindOfClass:[MainFrameViewController class]]) {
            [(MainFrameViewController*)root quitAppAfterStreamOnHostAddress:self.streamConfig.host];
        }
        [self returnToMainFrame];
    }
}

// New stream settings from the menu: reconnect with them (the game keeps running on the PC), as on iPhone
- (void)tvReconnect {
    if (!_tvConnectionReady || _tvReconnecting) {
        return;
    }
    _settings = [[[DataManager alloc] init] getSettings];
    int width = [_settings.width intValue];
    int height = [_settings.height intValue];
    int frameRate = [_settings.framerate intValue];
    if (frameRate > [UIScreen mainScreen].maximumFramesPerSecond) {
        frameRate = (int)[UIScreen mainScreen].maximumFramesPerSecond;
    }
    Log(LOG_I, @"Reconnecting the stream at %dx%d %d FPS, %d kbps", width, height, frameRate, [_settings.bitrate intValue]);
    _tvReconnecting = YES;
    _tvConnectionReady = NO;
    if (_statsUpdateTimer != nil) {
        [_statsUpdateTimer invalidate];
        _statsUpdateTimer = nil;
    }
    [self updateOverlayText:nil];
    
    // Black, a spinner and a line, removed by the connection callbacks as on the first connection
    UIView* overlay = [[UIView alloc] initWithFrame:self.view.bounds];
    overlay.backgroundColor = [UIColor blackColor];
    overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    UIActivityIndicatorView* spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    spinner.color = [UIColor whiteColor];
    [spinner startAnimating];
    UILabel* label = [[UILabel alloc] init];
    label.textColor = [UIColor whiteColor];
    label.text = [NSString stringWithFormat:@"Reconnecting %@ at %dx%d...", self.streamConfig.appName ?: @"", width, height];
    [label sizeToFit];
    CGPoint middle = CGPointMake(CGRectGetMidX(overlay.bounds), CGRectGetMidY(overlay.bounds));
    label.center = middle;
    spinner.center = CGPointMake(middle.x, middle.y - label.frame.size.height - spinner.frame.size.height);
    [overlay addSubview:spinner];
    [overlay addSubview:label];
    [self.view addSubview:overlay];
    [_loadingBackground removeFromSuperview];
    _loadingBackground = overlay;
    [_stageLabel removeFromSuperview];
    _stageLabel = label;
    [_spinner removeFromSuperview];
    _spinner = spinner;
    
    StreamManager* oldStream = _streamMan;
    _streamMan = nil;
    [oldStream stopStreamWithCompletion:^{
        // A moment for the PC to close the old session before resuming
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            for (CALayer* layer in [self->_streamView.layer.sublayers copy]) {
                if ([layer isKindOfClass:[AVSampleBufferDisplayLayer class]]) {
                    [layer removeFromSuperlayer];
                }
            }
            self.streamConfig.width = width;
            self.streamConfig.height = height;
            self.streamConfig.frameRate = frameRate;
            [MainFrameViewController applyVideoSettings:self->_settings toConfig:self.streamConfig];
            self.streamConfig.multiController = self->_settings.multiController;
            self.streamConfig.gamepadMask = [ControllerSupport getConnectedGamepadMask:self.streamConfig];
            [self->_controllerSupport setMultiController:self.streamConfig.multiController];
            [self->_streamView updateStreamAspectRatio:(float)width / (float)height];
            
            self->_tvReconnecting = NO;
            UIApplication.sharedApplication.idleTimerDisabled = YES;
            self->_streamMan = [[StreamManager alloc] initWithConfig:self.streamConfig
                                                          renderView:self->_streamView
                                                 connectionCallbacks:self];
            NSOperationQueue* opQueue = [[NSOperationQueue alloc] init];
            [opQueue addOperation:self->_streamMan];
        });
    }];
}

// ControllerSupportDelegate: holding Start opens or closes the menu; while it's open the system focus moves
// through it (controllerUserInteractionEnabled), so nothing else to do with the controller here
- (void)streamMenuRequested {
    if (_tvMenu.isOpen) {
        [_tvMenu close];
    }
    else {
        [self openTVMenu];
    }
}

- (BOOL)streamMenuVisible {
    return _tvMenu.isOpen;
}

- (void)streamMenuNavigate:(NSString*)action { }
#endif

- (void) connectionStarted {
    Log(LOG_I, @"Connection started");
    dispatch_async(dispatch_get_main_queue(), ^{
        // Leave the spinner spinning until it's obscured by
        // the first frame of video.
        self->_stageLabel.hidden = YES;
        self->_tipLabel.hidden = YES;
        
        // Fade the game art out as the video takes over
        UIView* loadingBackground = self->_loadingBackground;
        self->_loadingBackground = nil;
        [UIView animateWithDuration:0.3 animations:^{
            loadingBackground.alpha = 0;
        } completion:^(BOOL finished) {
            [loadingBackground removeFromSuperview];
        }];
        
        [self->_streamView showOnScreenControls];
        
        [self->_controllerSupport connectionEstablished];
        
#if !TARGET_OS_TV
        // Starlight: the menu is ready behind the on-screen controller's ••• (or the long press at the top)
        if (self->_externalWindow == nil) {
            [self prepareStreamMenuOn:self];
        }
#endif
        
#if !TARGET_OS_TV
        // Handoff: connected, so no more retries; offer this stream to the user's other devices
        self.streamConfig.handoffRetryUntil = nil;
        [self advertiseHandoff];
        
        // Rubylight: watch for devices asking to join this game
        [self startGuestsPolling];
        
        // The stream may have changed screens while connecting
        self->_connectionReady = YES;
#if !TARGET_OS_TV
        self->_curtainFirstFrame = [NSDate date];
        [self moveCurtainToStreamScreen];
#endif
        [self checkStreamResolution];
#endif
        
#if TARGET_OS_TV
        self->_tvConnectionReady = YES;
        self->_tvReconnecting = NO;
        [self prepareTVMenu];
        // Rubylight: the curtain stays over the picture until the game is in front; guests may ask to join
        self->_connectionReady = YES;
        self->_curtainFirstFrame = [NSDate date];
        [self moveCurtainToStreamScreen];
        [self.view bringSubviewToFront:self->_tvMenu.viewController.view];
        [self startGuestsPolling];
#endif
        
        if (self->_settings.statsOverlay) {
            self->_statsUpdateTimer = [NSTimer scheduledTimerWithTimeInterval:1.0f
                                                                       target:self
                                                                     selector:@selector(updateStatsOverlay)
                                                                     userInfo:nil
                                                                      repeats:YES];
        }
#if TARGET_OS_TV
        [self->_tvMenu setStatsVisible:(self->_statsUpdateTimer != nil)];
#endif
    });
}

- (void)connectionTerminated:(int)errorCode {
    Log(LOG_I, @"Connection terminated: %d", errorCode);
#if !TARGET_OS_TV
    if (_reconnecting) {
        // The old connection, stopped to reconnect
        return;
    }
#else
    if (_tvReconnecting) {
        return;
    }
#endif
    
    unsigned int portFlags = LiGetPortFlagsFromTerminationErrorCode(errorCode);
    unsigned int portTestResults = LiTestClientConnectivity(CONN_TEST_SERVER, 443, portFlags);
    
    dispatch_async(dispatch_get_main_queue(), ^{
        // Allow the display to go to sleep now
        [UIApplication sharedApplication].idleTimerDisabled = NO;
        
        NSString* title;
        NSString* message;
        
        if (portTestResults != ML_TEST_RESULT_INCONCLUSIVE && portTestResults != 0) {
            title = @"Connection Error";
            message = @"Your device's network connection is blocking Moonlight. Streaming may not work while connected to this network.";
        }
        else {
            switch (errorCode) {
                case ML_ERROR_GRACEFUL_TERMINATION:
                    [self returnToMainFrame];
                    return;
                    
                case ML_ERROR_NO_VIDEO_TRAFFIC:
                    title = @"Connection Error";
                    message = @"No video received from host.";
                    if (portFlags != 0) {
                        char failingPorts[256];
                        LiStringifyPortFlags(portFlags, "\n", failingPorts, sizeof(failingPorts));
                        message = [message stringByAppendingString:[NSString stringWithFormat:@"\n\nCheck your firewall and port forwarding rules for port(s):\n%s", failingPorts]];
                    }
                    break;
                    
                case ML_ERROR_NO_VIDEO_FRAME:
                    title = @"Connection Error";
                    message = @"Your network connection isn't performing well. Reduce your video bitrate setting or try a faster connection.";
                    break;
                    
                case ML_ERROR_UNEXPECTED_EARLY_TERMINATION:
                case ML_ERROR_PROTECTED_CONTENT:
                    title = @"Connection Error";
                    message = @"Something went wrong on your host PC when starting the stream.\n\nMake sure you don't have any DRM-protected content open on your host PC. You can also try restarting your host PC.\n\nIf the issue persists, try reinstalling your GPU drivers and GeForce Experience.";
                    break;
                    
                case ML_ERROR_FRAME_CONVERSION:
                    title = @"Connection Error";
                    message = @"The host PC reported a fatal video encoding error.\n\nTry disabling HDR mode, changing the streaming resolution, or changing your host PC's display resolution.";
                    break;
                    
                default:
                {
                    NSString* errorString;
                    if (abs(errorCode) > 1000) {
                        // We'll assume large errors are hex values
                        errorString = [NSString stringWithFormat:@"%08X", (uint32_t)errorCode];
                    }
                    else {
                        // Smaller values will just be printed as decimal (probably errno.h values)
                        errorString = [NSString stringWithFormat:@"%d", errorCode];
                    }
                    
                    title = @"Connection Terminated";
                    message = [NSString stringWithFormat: @"The connection was terminated\n\nError code: %@", errorString];
                    break;
                }
            }
        }
        
        UIAlertController* conTermAlert = [UIAlertController alertControllerWithTitle:title
                                                                              message:message
                                                                       preferredStyle:UIAlertControllerStyleAlert];
        [Utils addHelpOptionToDialog:conTermAlert];
        [conTermAlert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
            [self returnToMainFrame];
        }]];
        [[self alertPresenter] presentViewController:conTermAlert animated:YES completion:nil];
    });

    [_streamMan stopStream];
}

- (void) stageStarting:(const char*)stageName {
    Log(LOG_I, @"Starting %s", stageName);
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString* lowerCase = [NSString stringWithFormat:@"%s in progress...", stageName];
        NSString* titleCase = [[[lowerCase substringToIndex:1] uppercaseString] stringByAppendingString:[lowerCase substringFromIndex:1]];
        [self->_stageLabel setText:titleCase];
        [self->_stageLabel sizeToFit];
        UIView* parent = self->_stageLabel.superview ?: self.view;
        self->_stageLabel.center = CGPointMake(parent.bounds.size.width / 2, self->_stageLabel.center.y);
    });
}

- (void) stageComplete:(const char*)stageName {
}

- (void) stageFailed:(const char*)stageName withError:(int)errorCode portTestFlags:(int)portTestFlags {
    Log(LOG_I, @"Stage %s failed: %d", stageName, errorCode);
#if !TARGET_OS_TV
    if (_reconnecting || [self retryHandoffResume]) {
        return;
    }
#endif
    
    unsigned int portTestResults = LiTestClientConnectivity(CONN_TEST_SERVER, 443, portTestFlags);

    dispatch_async(dispatch_get_main_queue(), ^{
        // Allow the display to go to sleep now
        [UIApplication sharedApplication].idleTimerDisabled = NO;
        
        NSString* message = [NSString stringWithFormat:@"%s failed with error %d", stageName, errorCode];
        if (portTestFlags != 0) {
            char failingPorts[256];
            LiStringifyPortFlags(portTestFlags, "\n", failingPorts, sizeof(failingPorts));
            message = [message stringByAppendingString:[NSString stringWithFormat:@"\n\nCheck your firewall and port forwarding rules for port(s):\n%s", failingPorts]];
        }
        if (portTestResults != ML_TEST_RESULT_INCONCLUSIVE && portTestResults != 0) {
            message = [message stringByAppendingString:@"\n\nYour device's network connection is blocking Moonlight. Streaming may not work while connected to this network."];
        }
        
        UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"Connection Failed"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [Utils addHelpOptionToDialog:alert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
            [self returnToMainFrame];
        }]];
        [[self alertPresenter] presentViewController:alert animated:YES completion:nil];
    });
    
    [_streamMan stopStream];
}

- (void) launchFailed:(NSString*)message {
    Log(LOG_I, @"Launch failed: %@", message);
#if !TARGET_OS_TV
    if (_reconnecting || [self retryHandoffResume]) {
        return;
    }
#endif
    
    dispatch_async(dispatch_get_main_queue(), ^{
        // Allow the display to go to sleep now
        [UIApplication sharedApplication].idleTimerDisabled = NO;
        
        UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"Connection Error"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [Utils addHelpOptionToDialog:alert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
            [self returnToMainFrame];
        }]];
        [[self alertPresenter] presentViewController:alert animated:YES completion:nil];
    });
}

- (void)rumble:(unsigned short)controllerNumber lowFreqMotor:(unsigned short)lowFreqMotor highFreqMotor:(unsigned short)highFreqMotor {
    Log(LOG_I, @"Rumble on gamepad %d: %04x %04x", controllerNumber, lowFreqMotor, highFreqMotor);
    
    [_controllerSupport rumble:controllerNumber lowFreqMotor:lowFreqMotor highFreqMotor:highFreqMotor];
}

- (void) rumbleTriggers:(uint16_t)controllerNumber leftTrigger:(uint16_t)leftTrigger rightTrigger:(uint16_t)rightTrigger {
    Log(LOG_I, @"Trigger rumble on gamepad %d: %04x %04x", controllerNumber, leftTrigger, rightTrigger);
    
    [_controllerSupport rumbleTriggers:controllerNumber leftTrigger:leftTrigger rightTrigger:rightTrigger];
}

- (void) setMotionEventState:(uint16_t)controllerNumber motionType:(uint8_t)motionType reportRateHz:(uint16_t)reportRateHz {
    Log(LOG_I, @"Set motion state on gamepad %d: %02x %u Hz", controllerNumber, motionType, reportRateHz);
    
    [_controllerSupport setMotionEventState:controllerNumber motionType:motionType reportRateHz:reportRateHz];
}

- (void) setControllerLed:(uint16_t)controllerNumber r:(uint8_t)r g:(uint8_t)g b:(uint8_t)b {
    Log(LOG_I, @"Set controller LED on gamepad %d: l%02x%02x%02x", controllerNumber, r, g, b);
    
    [_controllerSupport setControllerLed:controllerNumber r:r g:g b:b];
}

- (void) setAdaptiveTriggers:(uint16_t)controllerNumber eventFlags:(uint8_t)eventFlags typeLeft:(uint8_t)typeLeft left:(NSData*)left typeRight:(uint8_t)typeRight right:(NSData*)right {
    Log(LOG_I, @"Set adaptive triggers on gamepad %d: flags %02x left %02x right %02x", controllerNumber, eventFlags, typeLeft, typeRight);
    
    [_controllerSupport setAdaptiveTriggers:controllerNumber eventFlags:eventFlags typeLeft:typeLeft left:left typeRight:typeRight right:right];
}

- (void)connectionStatusUpdate:(int)status {
    Log(LOG_W, @"Connection status update: %d", status);

    // The stats overlay takes precedence over these warnings
    if (_statsUpdateTimer != nil) {
        return;
    }
    
    dispatch_async(dispatch_get_main_queue(), ^{
        switch (status) {
            case CONN_STATUS_OKAY:
                [self updateOverlayText:nil];
                break;
                
            case CONN_STATUS_POOR:
                if (self->_streamConfig.bitRate > 5000) {
                    [self updateOverlayText:@"Slow connection to PC\nReduce your bitrate"];
                }
                else {
                    [self updateOverlayText:@"Poor connection to PC"];
                }
                break;
        }
    });
}

- (void) updatePreferredDisplayMode:(BOOL)streamActive {
#if TARGET_OS_TV
    if (@available(tvOS 11.2, *)) {
        UIWindow* window = [[[UIApplication sharedApplication] delegate] window];
        AVDisplayManager* displayManager = [window avDisplayManager];
        
        // This logic comes from Kodi and MrMC
        if (streamActive) {
            int dynamicRange;
            
            if (LiGetCurrentHostDisplayHdrMode()) {
                dynamicRange = 2; // HDR10
            }
            else {
                dynamicRange = 0; // SDR
            }
            
            AVDisplayCriteria* displayCriteria = [[AVDisplayCriteria alloc] initWithRefreshRate:[_settings.framerate floatValue]
                                                                              videoDynamicRange:dynamicRange];
            displayManager.preferredDisplayCriteria = displayCriteria;
        }
        else {
            // Switch back to the default display mode
            displayManager.preferredDisplayCriteria = nil;
        }
    }
#endif
}

- (void) setHdrMode:(bool)enabled {
    Log(LOG_I, @"HDR is now: %s", enabled ? "active" : "inactive");
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updatePreferredDisplayMode:YES];
    });
}

- (void) videoContentShown {
    [_spinner stopAnimating];
    [self.view setBackgroundColor:[UIColor blackColor]];
#if !TARGET_OS_TV
    // Called on every IDR frame: also picks up a display layer recreated after a decoder error
    [self setupPictureInPicture];
#endif
}

- (void)didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
    // Dispose of any resources that can be recreated.
}

- (void)gamepadPresenceChanged {
#if !TARGET_OS_TV
    if (@available(iOS 11.0, *)) {
        [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    }
#endif
}

- (void)mousePresenceChanged {
#if !TARGET_OS_TV
    if (@available(iOS 14.0, *)) {
        [self setNeedsUpdateOfPrefersPointerLocked];
    }
#endif
}

- (void) streamExitRequested {
    Log(LOG_I, @"Gamepad combo requested stream exit");
    
    [self returnToMainFrame];
}

- (void)userInteractionBegan {
    // Disable hiding home bar when user is interacting.
    // iOS will force it to be shown anyway, but it will
    // also discard our edges deferring system gestures unless
    // we willingly give up home bar hiding preference.
    _userIsInteracting = YES;
#if !TARGET_OS_TV
    if (@available(iOS 11.0, *)) {
        [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    }
#endif
}

- (void)userInteractionEnded {
    // Enable home bar hiding again if conditions allow
    _userIsInteracting = NO;
#if !TARGET_OS_TV
    if (@available(iOS 11.0, *)) {
        [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    }
#endif
}

#if !TARGET_OS_TV
// Require a confirmation when streaming to activate a system gesture
- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures {
    // With the stream on the TV, the iPhone shows a normal interface
    return _externalWindow != nil ? UIRectEdgeNone : UIRectEdgeAll;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    if (_externalWindow != nil) {
        return NO;
    }
    if ([_controllerSupport getConnectedGamepadCount] > 0 &&
        [_streamView getCurrentOscState] == OnScreenControlsLevelOff &&
        _userIsInteracting == NO) {
        // Autohide the home bar when a gamepad is connected
        // and the on-screen controls are disabled. We can't
        // do this all the time because any touch on the display
        // will cause the home indicator to reappear, and our
        // preferredScreenEdgesDeferringSystemGestures will also
        // be suppressed (leading to possible errant exits of the
        // stream).
        return YES;
    }
    
    return NO;
}

- (BOOL)shouldAutorotate {
    return YES;
}

// Starlight: no system status bar over the stream
- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (BOOL)prefersPointerLocked {
    // Pointer lock breaks the UIKit mouse APIs, which is a problem because
    // GCMouse is horribly broken on iOS 14.0 for certain mice. Only lock
    // the cursor if there is a GCMouse present.
    return [GCMouse mice].count > 0;
}
#endif


#if !TARGET_OS_TV
#pragma mark - Picture in Picture (Starlight)

- (BOOL)pipSettingEnabled {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"StarlightPiPEnabled"];
}

- (BOOL)pipAutoStartEnabled {
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:@"StarlightPiPAuto"];
    return value == nil ? YES : [value boolValue];
}

- (BOOL)pipKeepsStreamAlive {
    return _pipStarting || _pipActive;
}

- (BOOL)pipCanStartAutomatically {
    if (@available(iOS 15.0, *)) {
        AVPictureInPictureController* pip = _pipController;
        return pip != nil && pip.canStartPictureInPictureAutomaticallyFromInline;
    }
    return NO;
}

- (BOOL)pipCanStartManually {
    if (@available(iOS 15.0, *)) {
        AVPictureInPictureController* pip = _pipController;
        return pip != nil && !pip.isPictureInPictureActive;
    }
    return NO;
}

- (AVSampleBufferDisplayLayer*)currentDisplayLayer {
    for (CALayer* layer in _streamView.layer.sublayers) {
        if ([layer isKindOfClass:[AVSampleBufferDisplayLayer class]]) {
            return (AVSampleBufferDisplayLayer*)layer;
        }
    }
    return nil;
}

- (void)setupPictureInPicture {
    // Not while the stream is on the TV: it can't be in two places
    if (![self pipSettingEnabled] || _externalWindow != nil || _leavingStream) {
        return;
    }
    if (@available(iOS 15.0, *)) {
        if (![AVPictureInPictureController isPictureInPictureSupported]) {
            return;
        }
        AVSampleBufferDisplayLayer* layer = [self currentDisplayLayer];
        if (layer == nil) {
            return;
        }
        AVPictureInPictureController* pip = _pipController;
        if (pip != nil && pip.contentSource.sampleBufferDisplayLayer == layer) {
            return;
        }
        AVPictureInPictureControllerContentSource* source =
            [[AVPictureInPictureControllerContentSource alloc] initWithSampleBufferDisplayLayer:layer
                                                                               playbackDelegate:self];
        if (pip != nil) {
            // The renderer recreated its layer (decoder error): point PiP at the new one
            pip.contentSource = source;
            return;
        }
        pip = [[AVPictureInPictureController alloc] initWithContentSource:source];
        pip.delegate = self;
        pip.requiresLinearPlayback = YES;
        pip.canStartPictureInPictureAutomaticallyFromInline = [self pipAutoStartEnabled];
        _pipController = pip;
        Log(LOG_I, @"Picture in Picture ready (automatic start: %d)", [self pipAutoStartEnabled]);
    }
}

- (void)startPictureInPicture {
    if (@available(iOS 15.0, *)) {
        AVPictureInPictureController* pip = _pipController;
        if (pip != nil && pip.isPictureInPicturePossible) {
            [pip startPictureInPicture];
        }
        else {
            Log(LOG_W, @"Picture in Picture isn't possible right now");
        }
    }
}

- (void)tearDownPictureInPicture {
    if (@available(iOS 15.0, *)) {
        AVPictureInPictureController* pip = _pipController;
        _pipController = nil;
        if (pip != nil) {
            pip.delegate = nil;
            if (pip.isPictureInPictureActive) {
                [pip stopPictureInPicture];
            }
        }
    }
    _pipStarting = NO;
    _pipActive = NO;
}

// AVPictureInPictureSampleBufferPlaybackDelegate: a live stream, never paused, no timeline

- (void)pictureInPictureController:(AVPictureInPictureController *)pictureInPictureController setPlaying:(BOOL)playing API_AVAILABLE(ios(15.0)) {
}

- (CMTimeRange)pictureInPictureControllerTimeRangeForPlayback:(AVPictureInPictureController *)pictureInPictureController API_AVAILABLE(ios(15.0)) {
    return CMTimeRangeMake(kCMTimeNegativeInfinity, kCMTimePositiveInfinity);
}

- (BOOL)pictureInPictureControllerIsPlaybackPaused:(AVPictureInPictureController *)pictureInPictureController API_AVAILABLE(ios(15.0)) {
    return NO;
}

- (void)pictureInPictureController:(AVPictureInPictureController *)pictureInPictureController didTransitionToRenderSize:(CMVideoDimensions)newRenderSize API_AVAILABLE(ios(15.0)) {
}

- (void)pictureInPictureController:(AVPictureInPictureController *)pictureInPictureController skipByInterval:(CMTime)skipInterval completionHandler:(void (^)(void))completionHandler API_AVAILABLE(ios(15.0)) {
    completionHandler();
}

// AVPictureInPictureControllerDelegate

- (void)pictureInPictureControllerWillStartPictureInPicture:(AVPictureInPictureController *)pictureInPictureController {
    Log(LOG_I, @"Picture in Picture starting");
    _pipStarting = YES;
    [self hideStreamMenu];
}

- (void)pictureInPictureControllerDidStartPictureInPicture:(AVPictureInPictureController *)pictureInPictureController {
    _pipStarting = NO;
    _pipActive = YES;
    // The stream continues in the background: don't let the inactivity timer end it
    if (_inactivityTimer != nil) {
        [_inactivityTimer invalidate];
        _inactivityTimer = nil;
    }
}

- (void)pictureInPictureController:(AVPictureInPictureController *)pictureInPictureController failedToStartPictureInPictureWithError:(NSError *)error {
    Log(LOG_W, @"Picture in Picture failed to start: %@", error);
    _pipStarting = NO;
    _pipActive = NO;
    if ([UIApplication sharedApplication].applicationState == UIApplicationStateBackground && !_leavingStream) {
        [self terminateForBackgrounding];
    }
}

- (void)pictureInPictureController:(AVPictureInPictureController *)pictureInPictureController restoreUserInterfaceForPictureInPictureStopWithCompletionHandler:(void (^)(BOOL))completionHandler {
    // The user tapped the button to go back to the full-screen stream
    _pipRestoring = YES;
    completionHandler(YES);
}

- (void)pictureInPictureControllerDidStopPictureInPicture:(AVPictureInPictureController *)pictureInPictureController {
    BOOL restoring = _pipRestoring;
    _pipRestoring = NO;
    _pipActive = NO;
    _pipStarting = NO;
    if (!restoring && !_leavingStream &&
        [UIApplication sharedApplication].applicationState != UIApplicationStateActive) {
        // The PiP window was closed while Starlight is in the background: end the stream
        Log(LOG_I, @"Picture in Picture closed: ending the stream");
        [self terminateForBackgrounding];
    }
}

#pragma mark - External display (Starlight)

// 0 = Mirror (iOS default), 1 = Second Screen
- (NSInteger)externalDisplayMode {
    return [[NSUserDefaults standardUserDefaults] integerForKey:@"StarlightExternalDisplayMode"];
}

- (UIWindowScene*)connectedExternalScene {
    UIWindowScene* scene = [StarlightSceneDelegate externalDisplayScene];
    if (scene == nil || scene.activationState == UISceneActivationStateUnattached) {
        return nil;
    }
    return scene;
}

- (void)externalScreensChanged:(NSNotification*)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateExternalDisplay];
        [self->_streamMenu setDisplayOption:[self displayMenuOption]];
    });
}

// Stream menu: 0 = no TV, 1 = mirroring (offer External Display), 2 = on the TV (offer Mirror Display)
- (NSInteger)displayMenuOption {
    if ([self connectedExternalScene] == nil) {
        return 0;
    }
    return _externalWindow != nil ? 2 : 1;
}

- (BOOL)wantsSecondScreen {
    if (_externalOverride != 0) {
        return _externalOverride == 1;
    }
    return [self externalDisplayMode] == 1;
}

- (void)updateExternalDisplay {
    if (_leavingStream) {
        return;
    }
    UIWindowScene* scene = [self wantsSecondScreen] ? [self connectedExternalScene] : nil;
    if (scene != nil && _externalWindow == nil) {
        [self attachToExternalScene:scene];
    }
    else if (scene == nil && _externalWindow != nil) {
        [self detachFromExternalScreen];
    }
    [self checkStreamResolution];
}

// The view that holds the video: the zoomable scroll view in touchscreen mode, else the stream view
- (UIView*)streamContainer {
    return _scrollView != nil ? (UIView*)_scrollView : (UIView*)_streamView;
}

- (void)moveStreamContainerTo:(UIView*)parent frame:(CGRect)frame atBottom:(BOOL)atBottom {
    UIView* container = [self streamContainer];
    [container removeFromSuperview];
    if (_scrollView != nil) {
        _scrollView.zoomScale = 1.0;
    }
    container.frame = frame;
    container.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    if (_scrollView != nil) {
        _streamView.frame = _scrollView.bounds;
    }
    if (atBottom) {
        [parent insertSubview:container atIndex:0];
    }
    else {
        [parent addSubview:container];
    }
    [self layoutDisplayLayer];
}

// Same sizing rule as VideoDecoderRenderer: fit the stream's aspect ratio inside the view
- (void)layoutDisplayLayer {
    AVSampleBufferDisplayLayer* layer = [self currentDisplayLayer];
    if (layer == nil || self.streamConfig.height == 0) {
        return;
    }
    CGRect bounds = _streamView.bounds;
    CGFloat aspect = (CGFloat)self.streamConfig.width / (CGFloat)self.streamConfig.height;
    CGSize size;
    if (bounds.size.width > bounds.size.height * aspect) {
        size = CGSizeMake(bounds.size.height * aspect, bounds.size.height);
    }
    else {
        size = CGSizeMake(bounds.size.width, bounds.size.width / aspect);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.position = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
    layer.bounds = CGRectMake(0, 0, size.width, size.height);
    [CATransaction commit];
}

- (void)attachToExternalScene:(UIWindowScene*)scene {
    UIScreen* screen = scene.screen;
    Log(LOG_I, @"External display connected (%.0fx%.0f): moving the stream to the TV",
        screen.bounds.size.width, screen.bounds.size.height);
    
    // Picture in Picture needs the video on the iPhone; the stream menu reopens on the TV
    [self tearDownPictureInPicture];
    [self hideStreamMenu];
    
    screen.overscanCompensation = UIScreenOverscanCompensationNone;
    UIWindow* window = [[UIWindow alloc] initWithWindowScene:scene];
    window.frame = scene.coordinateSpace.bounds;
    // A GCEventViewController (UIKit interaction off), like this screen: with GCSupportsControllerUserInteraction
    // on, a plain view controller would let UIKit take the controller and the game would stop getting it
    GCEventViewController* root = [[GCEventViewController alloc] init];
    root.controllerUserInteractionEnabled = NO;
    root.view.backgroundColor = [UIColor blackColor];
    window.rootViewController = root;
    window.hidden = NO;
    _externalWindow = window;
    
    [self moveStreamContainerTo:root.view frame:window.bounds atBottom:NO];
    // Second Screen: the touch controls and the keyboard go on the device, over the artwork
    [self showCompanionPanel];
    
    [self setNeedsUpdateOfScreenEdgesDeferringSystemGestures];
    [self setNeedsUpdateOfHomeIndicatorAutoHidden];
}

- (void)detachFromExternalScreen {
    Log(LOG_I, @"Moving the stream back to the device");
    [self hideStreamMenu];
    [self hideCompanionPanel];
    [self moveStreamContainerTo:self.view frame:self.view.bounds atBottom:YES];
    _externalWindow.hidden = YES;
    _externalWindow = nil;
    
    [self setNeedsUpdateOfScreenEdgesDeferringSystemGestures];
    [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    [self setupPictureInPicture];
}

// Stream is ending: just let go of the TV (iOS goes back to mirroring)
- (void)tearDownExternalDisplay {
    if (_externalWindow == nil) {
        return;
    }
    [self hideStreamMenu];
    [self hideCompanionPanel];
    _externalWindow.hidden = YES;
    _externalWindow = nil;
}

// On the device while the stream plays on the TV: the game's artwork, full screen, with the touch controls
// (when they're on) and the keyboard. A tap away from the controls opens the stream menu on the device.
- (void)showCompanionPanel {
    // Can only present once this screen is on screen (viewDidAppear calls this again)
    if (_companionVC != nil || self.view.window == nil) {
        return;
    }
    // Same as the TV window: the controller must keep going to the game, not to UIKit
    GCEventViewController* page = [[GCEventViewController alloc] init];
    page.controllerUserInteractionEnabled = NO;
    page.view.backgroundColor = [UIColor blackColor];
    
    SteamGridDBManager* sgdb = [SteamGridDBManager sharedManager];
    NSString* appName = self.streamConfig.appName ?: @"";
    NSString* path = [sgdb cachedPathForAppName:appName kind:SteamGridDBKindHero]
        ?: [sgdb cachedPathForAppName:appName kind:SteamGridDBKindGrid];
    UIImage* image = path != nil ? [UIImage imageWithContentsOfFile:path] : nil;
    if (image != nil) {
        UIImageView* art = [[UIImageView alloc] initWithFrame:page.view.bounds];
        art.image = image;
        art.contentMode = UIViewContentModeScaleAspectFill;
        art.clipsToBounds = YES;
        art.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        art.accessibilityLabel = [NSString stringWithFormat:@"%@, playing on the TV", appName];
        [page.view addSubview:art];
    }
    StarlightCompanionView* touches = [[StarlightCompanionView alloc] initWithFrame:page.view.bounds];
    touches.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    touches.streamView = _streamView;
    __weak typeof(self) weakSelf = self;
    touches.onTap = ^{
        [weakSelf companionTapped];
    };
    [page.view addSubview:touches];
    [_streamView setOnScreenControlsHostView:touches];
    [_streamView setKeyboardHostView:touches];
    
    // Presented full screen, so it fills the device whatever the stream view's geometry
    page.modalPresentationStyle = UIModalPresentationOverFullScreen;
    page.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    _companionVC = page;
    [[self alertPresenter] presentViewController:page animated:YES completion:nil];
}

- (void)companionTapped {
    if ([self streamMenuVisible]) {
        return;
    }
    _menuOnDevice = YES;
    [self showStreamMenu];
}

- (void)hideCompanionPanel {
    if (_companionVC == nil) {
        return;
    }
    UIViewController* page = _companionVC;
    _companionVC = nil;
    // The touch controls and the keyboard come back to the stream view
    [_streamView setOnScreenControlsHostView:nil];
    [_streamView setKeyboardHostView:nil];
    if (page.presentingViewController != nil) {
        [page.presentingViewController dismissViewControllerAnimated:NO completion:nil];
    }
}
#endif

@end
