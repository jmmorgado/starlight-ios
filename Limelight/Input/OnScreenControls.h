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
// The style shown now (Off while hidden)
- (void) setLevel:(OnScreenControlsLevel)level;
// Drawn as Off (and touches ignored) while suppressed (the stream is on a TV); the level is kept for when it ends
- (void) setSuppressed:(BOOL)suppressed;
// The stream menu is open: the controls fade away, and come back when it closes
- (void) setFaded:(BOOL)faded;
- (OnScreenControlsLevel) getLevel;
// Shown and taking touches right now
- (BOOL) isVisible;
- (void) setSwapABXY:(BOOL)swap;
- (void) show;

@end
