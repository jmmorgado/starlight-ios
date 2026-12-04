//
//  StreamView.h
//  Moonlight
//
//  Created by Cameron Gutman on 10/19/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

#import "ControllerSupport.h"
#import "OnScreenControls.h"
#import "Moonlight-Swift.h"
#import "StreamConfiguration.h"

@protocol UserInteractionDelegate <NSObject>

- (void) userInteractionBegan;
- (void) userInteractionEnded;

@end

#if TARGET_OS_TV
@interface StreamView : UIView <X1KitMouseDelegate, UITextFieldDelegate>
#else
@interface StreamView : UIView <X1KitMouseDelegate, UITextFieldDelegate, UIPointerInteractionDelegate>
#endif

- (void) setupStreamView:(ControllerSupport*)controllerSupport
     interactionDelegate:(id<UserInteractionDelegate>)interactionDelegate
                  config:(StreamConfiguration*)streamConfig;
- (void) showOnScreenControls;
#if !TARGET_OS_TV
// Starlight: Second Screen puts the touch controls and the keyboard on the device (nil: back on this view)
- (void) setOnScreenControlsHostView:(UIView*)view;
- (void) setKeyboardHostView:(UIView*)view;
// Starlight: touches on the device's artwork in Second Screen (YES when the touch controls took them)
- (BOOL) companionTouchesBegan:(NSSet*)touches;
- (BOOL) companionTouchesMoved:(NSSet*)touches;
- (BOOL) companionTouchesEnded:(NSSet*)touches;
- (void) companionTouchesCancelled:(NSSet*)touches;
- (void) companionLayoutChanged;
#endif
// Starlight: the stream menu is open, so the on-screen controller fades away
- (void) setOnScreenControlsFaded:(BOOL)faded;
- (void) setOnScreenControlsSwapABXY:(BOOL)swap;
// The on-screen controller is on screen (so its ••• opens the menu, not the long press at the top)
- (BOOL) onScreenControlsVisible;
// Starlight: where the stream menu's ••• ball sits on the on-screen controller (shown NO when it's not on screen)
- (void) setOnScreenMenuAnchorChanged:(void (^)(BOOL shown, CGPoint center))block;
// Starlight: Touch Mode and Controller Layout changed from the stream menu, applied right away
- (void) applyOnScreenControlsLevel:(OnScreenControlsLevel)level absoluteTouch:(BOOL)absoluteTouch;
// Starlight: the stream was reconnected at another resolution
- (void) updateStreamAspectRatio:(float)aspectRatio;
- (OnScreenControlsLevel) getCurrentOscState;
- (void) toggleKeyboard;

#if !TARGET_OS_TV
- (void) updateCursorLocation:(CGPoint)location isMouse:(BOOL)isMouse;
#endif

@end
