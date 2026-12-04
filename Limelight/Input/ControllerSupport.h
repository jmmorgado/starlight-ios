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
// Starlight: a controller of a known type connected: Controller Layout is now its layout (to save)
- (void) controllerLayoutChanged:(NSInteger)layout;
// Starlight: On-Screen Gamepad turned on or off by itself (something connected or disconnected)
- (void) onScreenGamepadChanged:(BOOL)on;

@end

@interface ControllerSupport : NSObject

-(id) initWithConfig:(StreamConfiguration*)streamConfig delegate:(id<ControllerSupportDelegate>)delegate;
-(void) connectionEstablished;

// Starlight: the on-screen gamepad, in Controller Layout (Xbox / DualSense / Nintendo Switch, an
// OnScreenControlsLevel), shown while On-Screen Gamepad is on
-(void) configureOnScreenControls:(OnScreenControls*)osc layout:(NSInteger)layout absoluteTouch:(BOOL)absoluteTouch;
// On-Screen Gamepad: off with a controller, keyboard or mouse connected (or in touchscreen mode), on without;
// turned on or off by hand it stays so until something is connected or disconnected
-(void) setOnScreenGamepadOn:(BOOL)on;
-(BOOL) onScreenGamepadOn;
+(BOOL) onScreenGamepadPreference:(BOOL)absoluteTouch;
+(void) setOnScreenGamepadPreference:(BOOL)on absoluteTouch:(BOOL)absoluteTouch;
// Controller Layout as saved (1-3; anything else is Xbox)
+(NSInteger) controllerLayoutForSetting:(NSNumber*)setting;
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
