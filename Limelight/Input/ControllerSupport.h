//
//  ControllerSupport.h
//  Moonlight
//
//  Created by Cameron Gutman on 10/20/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

#import "StreamConfiguration.h"
#import "Controller.h"

@class OnScreenControls;

@protocol ControllerSupportDelegate <NSObject>

- (void) gamepadPresenceChanged;
- (void) mousePresenceChanged;
- (void) streamExitRequested;

@optional
// Starlight: holding Start toggles the stream menu; while it's open the controller navigates it
- (void) streamMenuRequested;
- (BOOL) streamMenuVisible;
// "up", "down", "select", "back"
- (void) streamMenuNavigate:(NSString*)action;
// While Start is held (menu closed): 0…1 of the hold, so the ••• button can stretch open like a pull;
// cancelled when Start is let go (or used with other buttons) before the menu opens
- (void) streamMenuHoldProgress:(CGFloat)progress;
- (void) streamMenuHoldCancelled;

// Starlight: holding Select opens the keyboard (the grid, since a controller is in use); same timing and
// stretch as the menu's, from a ball at the bottom centre
- (void) keyboardRequested;
- (void) keyboardHoldProgress:(CGFloat)progress;
- (void) keyboardHoldCancelled;
// While the controller keyboard is open the controller types on it and nothing reaches the PC.
// Actions: up, down, left, right, type (✕), delete (□), close (○), enter (Options), shift (R2),
// symbols (L2), dictateBegin / dictateEnd (△ held)
- (BOOL) controllerKeyboardVisible;
- (void) controllerKeyboardAction:(NSString*)action;
// A physical controller (or the on-screen one) was used: the keyboard opens as the grid
- (void) controllerUsed;

@end

@interface ControllerSupport : NSObject

-(id) initWithConfig:(StreamConfiguration*)streamConfig delegate:(id<ControllerSupportDelegate>)delegate;
-(void) connectionEstablished;

// Starlight: the on-screen controller (Off / Xbox / DualSense / Nintendo Switch, an OnScreenControlsLevel).
// It hides while a physical controller is connected, and comes back in that controller's style when it's
// disconnected. Pass nil to stop managing it (touchscreen mode, or Off).
-(void) configureOnScreenControls:(OnScreenControls*)osc choice:(NSInteger)choice;
// The ••• in the middle of the on-screen controller
-(void) oscMenuTapped;
-(void) cleanup;
-(Controller*) getOscController;

-(void) updateLeftStick:(Controller*)controller x:(short)x y:(short)y;
-(void) updateRightStick:(Controller*)controller x:(short)x y:(short)y;

-(void) updateLeftTrigger:(Controller*)controller left:(unsigned char)left;
-(void) updateRightTrigger:(Controller*)controller right:(unsigned char)right;
-(void) updateTriggers:(Controller*)controller left:(unsigned char)left right:(unsigned char)right;

-(void) updateButtonFlags:(Controller*)controller flags:(int)flags;
-(void) setButtonFlag:(Controller*)controller flags:(int)flags;
-(void) clearButtonFlag:(Controller*)controller flags:(int)flags;

-(void) updateFinished:(Controller*)controller;

-(void) rumble:(unsigned short)controllerNumber lowFreqMotor:(unsigned short)lowFreqMotor highFreqMotor:(unsigned short)highFreqMotor;
-(void) rumbleTriggers:(uint16_t)controllerNumber leftTrigger:(uint16_t)leftTrigger rightTrigger:(uint16_t)rightTrigger;
-(void) setMotionEventState:(uint16_t)controllerNumber motionType:(uint8_t)motionType reportRateHz:(uint16_t)reportRateHz;
-(void) setControllerLed:(uint16_t)controllerNumber r:(uint8_t)r g:(uint8_t)g b:(uint8_t)b;
-(void) setAdaptiveTriggers:(uint16_t)controllerNumber eventFlags:(uint8_t)eventFlags typeLeft:(uint8_t)typeLeft left:(NSData*)left typeRight:(uint8_t)typeRight right:(NSData*)right;
// Starlight: triggers go back to normal while the stream menu is open, and get the game's effect back after
-(void) setAdaptiveTriggersSuspended:(BOOL)suspended;

// "dualsense", "dualshock", "xbox", "switch" or "generic"
+(NSString*) kindForController:(GCController*)controller;
// What a PC was seen doing with controllers ("touchpad", "motion", "lightbar", "adaptiveTriggers"), for Settings
+(void) noteHostControllerFeature:(NSString*)feature supported:(BOOL)supported host:(NSString*)hostUUID;

+(int) getConnectedGamepadMask:(StreamConfiguration*)streamConfig;

-(NSUInteger) getConnectedGamepadCount;

// Starlight: changed from the stream menu's Stream Settings
-(void) setSwapABXYButtons:(BOOL)swap;
-(void) setMultiController:(BOOL)multiController;

@end
