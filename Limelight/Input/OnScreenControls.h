//
//  OnScreenControls.h
//  Moonlight
//
//  Created by Diego Waxemberg on 12/28/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//
//  Starlight: a glass on-screen controller, drawn as an Xbox, DualSense or Nintendo Switch controller.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class ControllerSupport;
@class StreamConfiguration;

@interface OnScreenControls : NSObject

// Stored in Settings as onscreenControls (0-3)
typedef NS_ENUM(NSInteger, OnScreenControlsLevel) {
    OnScreenControlsLevelOff = 0,
    OnScreenControlsLevelXbox = 1,
    OnScreenControlsLevelDualSense = 2,
    OnScreenControlsLevelSwitch = 3,
};

- (id) initWithView:(UIView*)view controllerSup:(ControllerSupport*)controllerSupport streamConfig:(StreamConfiguration*)streamConfig;
- (BOOL) handleTouchDownEvent:(NSSet*)touches;
- (BOOL) handleTouchUpEvent:(NSSet*)touches;
- (BOOL) handleTouchMovedEvent:(NSSet*)touches;
- (void) handleTouchCancelledEvent:(NSSet*)touches;
// On or right by a button or stick (kept out of a 3-finger tap)
- (BOOL) touchIsOnControl:(UITouch*)touch;
// The style shown now (Off while hidden)
- (void) setLevel:(OnScreenControlsLevel)level;
// The stream menu is open: the controls fade away, and come back when it closes
- (void) setFaded:(BOOL)faded;
- (OnScreenControlsLevel) getLevel;
// Shown and taking touches right now
- (BOOL) isVisible;
- (void) setSwapABXY:(BOOL)swap;
- (void) show;
// Drawn on another view, with touches given to it (Second Screen: the device's artwork)
- (void) setHostView:(UIView*)view;
// The host view's size changed
- (void) viewLayoutChanged;
// Where the stream menu's ••• ball goes (the middle of the controller's centre row), in the view's coordinates;
// shown NO when the controller isn't on screen. Called with the current state when set.
@property (nonatomic, copy) void (^onMenuAnchorChanged)(BOOL shown, CGPoint center);

@end
