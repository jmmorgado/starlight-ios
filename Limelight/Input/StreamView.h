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

@optional
// Starlight: a touch that moves the PC's mouse (not the on-screen controller, not touchscreen mode)
- (void) userMovedMouseByTouch;
// Starlight: the iOS keyboard was closed by the user (its hide key, a tap away from it, or the system hid it)
- (void) nativeKeyboardClosedByUser;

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
// Starlight: the stream menu is open, so the on-screen controller fades away
- (void) setOnScreenControlsFaded:(BOOL)faded;
- (void) setOnScreenControlsSwapABXY:(BOOL)swap;
// The on-screen controller is on screen (so its ••• opens the menu, not the long press at the top)
- (BOOL) onScreenControlsVisible;
// Starlight: the iOS keyboard, set up for a PC text field's type (Rubylight's 0x553B input_type and flags;
// pass -1 for a keyboard opened by hand)
- (void) openNativeKeyboardForInputType:(int)inputType flags:(int)flags;
- (void) closeNativeKeyboard;
- (BOOL) nativeKeyboardOpen;
// Starlight: a hardware keyboard went away while the keyboard was up: show the on-screen one
- (void) refreshNativeKeyboard;
// Starlight: Second Screen puts the keyboard and the touch controls on the device (nil: back on this view)
- (void) setKeyboardHostView:(UIView*)view;
#if !TARGET_OS_TV
- (void) setOnScreenControlsHostView:(UIView*)view;
// Starlight: touches on the device's artwork in Second Screen (YES when used by the controls or the keyboard)
- (void) companionLayoutChanged;
- (BOOL) companionTouchesBegan:(NSSet*)touches withEvent:(UIEvent*)event;
- (BOOL) companionTouchesMoved:(NSSet*)touches withEvent:(UIEvent*)event;
- (BOOL) companionTouchesEnded:(NSSet*)touches withEvent:(UIEvent*)event;
- (void) companionTouchesCancelled:(NSSet*)touches withEvent:(UIEvent*)event;
// Starlight: a touch on (or right by) a button or stick of the on-screen controller (not a 3-finger tap)
- (BOOL) touchIsOnScreenControl:(UITouch*)touch;
#endif
// Starlight: where the stream menu's ••• ball sits on the on-screen controller (shown NO when it's not on screen)
- (void) setOnScreenMenuAnchorChanged:(void (^)(BOOL shown, CGPoint center))block;
// Starlight: Touch Mode and On-Screen Controls changed from the stream menu, applied right away
- (void) applyOnScreenControlsLevel:(OnScreenControlsLevel)level absoluteTouch:(BOOL)absoluteTouch;
// Starlight: the stream was reconnected at another resolution
- (void) updateStreamAspectRatio:(float)aspectRatio;
- (OnScreenControlsLevel) getCurrentOscState;
- (CGSize) getVideoAreaSize;

#if !TARGET_OS_TV
- (void) updateCursorLocation:(CGPoint)location isMouse:(BOOL)isMouse;
#endif

@end
