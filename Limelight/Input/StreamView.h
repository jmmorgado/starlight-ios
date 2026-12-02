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
// Starlight: the iOS keyboard was closed by the user (Done, or the system hid it)
- (void) nativeKeyboardClosedByUser;
// A 3-finger tap: the stream's own keyboard
- (void) toggleKeyboardByTouch;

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
// Starlight: hide the touch controls while the stream is on the TV (Second Screen)
- (void) setOnScreenControlsSuppressed:(BOOL)suppressed;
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
// Text and keys typed outside the iOS keyboard (the controller keyboard, dictation)
- (void) sendTextToPC:(NSString*)text;
- (void) sendKeyTapToPC:(short)keyCode;
// Starlight: where the stream menu's ••• ball sits on the on-screen controller (shown NO when it's not on screen)
- (void) setOnScreenMenuAnchorChanged:(void (^)(BOOL shown, CGPoint center))block;
// Starlight: Touch Mode and On-Screen Controls changed from the stream menu, applied right away
- (void) applyOnScreenControlsLevel:(OnScreenControlsLevel)level absoluteTouch:(BOOL)absoluteTouch;
// Starlight: the stream was reconnected at another resolution
- (void) updateStreamAspectRatio:(float)aspectRatio;
- (OnScreenControlsLevel) getCurrentOscState;
- (void) toggleKeyboard;
- (CGSize) getVideoAreaSize;

#if !TARGET_OS_TV
- (void) updateCursorLocation:(CGPoint)location isMouse:(BOOL)isMouse;
#endif

@end
