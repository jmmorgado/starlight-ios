//
//  ControllerSupport.m
//  Moonlight
//
//  Created by Cameron Gutman on 10/20/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

#import "ControllerSupport.h"
#import <QuartzCore/QuartzCore.h>
#import "Controller.h"

#import "OnScreenControls.h"

#import "DataManager.h"
#include "Limelight.h"

@import GameController;
@import AudioToolbox;

static const double MOUSE_SPEED_DIVISOR = 1.25;

@implementation ControllerSupport {
    id _controllerConnectObserver;
    id _controllerDisconnectObserver;
    id _mouseConnectObserver;
    id _mouseDisconnectObserver;
    id _keyboardConnectObserver;
    id _keyboardDisconnectObserver;
    
    NSLock *_controllerStreamLock;
    NSMutableDictionary *_controllers;
    id<ControllerSupportDelegate> _delegate;
    
    float accumulatedDeltaX;
    float accumulatedDeltaY;
    float accumulatedScrollX;
    float accumulatedScrollY;
    
    OnScreenControls *_osc;
    Controller *_oscController;
    
#define EMULATING_SELECT     0x1
#define EMULATING_SPECIAL    0x2
    
    bool _oscEnabled;
    // Starlight: the on-screen controller chosen in Settings, and the style it shows now
    NSInteger _oscChoice;
    NSInteger _oscStyle;
    BOOL _adaptiveSuspended;
    NSString* _hostUUID;
    // Starlight: player 1 is being handed between the on-screen controller and a physical one; nothing is
    // announced or sent for it until the PC has had a moment to unplug the old one
    BOOL _handoverPending;
    CFTimeInterval _lastControllerUsedNotice;
    NSUInteger _handoverGeneration;
    char _controllerNumbers;
    bool _multiController;
    bool _swapABXYButtons;
}

// UPDATE_BUTTON_FLAG(controller, flag, pressed)
#define UPDATE_BUTTON_FLAG(controller, x, y) \
((y) ? [self setButtonFlag:controller flags:x] : [self clearButtonFlag:controller flags:x])

#define MAX_MAGNITUDE(x, y) (abs(x) > abs(y) ? (x) : (y))

-(void) rumble:(unsigned short)controllerNumber lowFreqMotor:(unsigned short)lowFreqMotor highFreqMotor:(unsigned short)highFreqMotor
{
    Controller* controller = [_controllers objectForKey:[NSNumber numberWithInteger:controllerNumber]];
    if (controller == nil && controllerNumber == 0 && _oscEnabled) {
        // TODO: Rumble emulation for OSC
    }
    if (controller == nil) {
        // No connected controller for this player
        return;
    }
    
    [controller.lowFreqMotor setMotorAmplitude:lowFreqMotor];
    [controller.highFreqMotor setMotorAmplitude:highFreqMotor];
}

-(void) rumbleTriggers:(uint16_t)controllerNumber leftTrigger:(uint16_t)leftTrigger rightTrigger:(uint16_t)rightTrigger
{
    Controller* controller = [_controllers objectForKey:[NSNumber numberWithInteger:controllerNumber]];
    if (controller == nil && controllerNumber == 0 && _oscEnabled) {
        // TODO: Trigger rumble emulation for OSC
    }
    if (controller == nil) {
        // No connected controller for this player
        return;
    }
    
    [controller.leftTriggerMotor setMotorAmplitude:leftTrigger];
    [controller.rightTriggerMotor setMotorAmplitude:rightTrigger];
}

- (void) setMotionEventState:(uint16_t)controllerNumber motionType:(uint8_t)motionType reportRateHz:(uint16_t)reportRateHz
{
    if (reportRateHz) {
        [ControllerSupport noteHostControllerFeature:@"motion" supported:YES host:_hostUUID];
    }
    if (@available(iOS 14.0, tvOS 14.0, *)) {
        Controller* controller = [_controllers objectForKey:[NSNumber numberWithInteger:controllerNumber]];
        if (controller == nil) {
            // No connected controller for this player
            return;
        }
        
        if (controller.gamepad.motion == nil) {
            // No motion supported for this controller
            return;
        }
        
        switch (motionType) {
            case LI_MOTION_TYPE_ACCEL:
                [controller.accelTimer invalidate];
                controller.accelTimer = nil;
                                                                
                if (reportRateHz && controller.gamepad.motion.hasGravityAndUserAcceleration) {
                    // Reset the last motion sample
                    GCAcceleration emptyAccelSample = {};
                    controller.lastAccelSample = emptyAccelSample;
                    
                    dispatch_sync(dispatch_get_main_queue(), ^{
                        controller.accelTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 / reportRateHz repeats:YES block:^(NSTimer *timer) {
                            // Don't send duplicate samples
                            GCAcceleration lastAccelSample = controller.lastAccelSample;
                            GCAcceleration accelSample = controller.gamepad.motion.acceleration;
                            if (memcmp(&accelSample, &lastAccelSample, sizeof(accelSample)) == 0) {
                                return;
                            }
                            controller.lastAccelSample = accelSample;
                            
                            // Convert g to m/s^2
                            LiSendControllerMotionEvent((uint8_t)controllerNumber,
                                                        LI_MOTION_TYPE_ACCEL,
                                                        accelSample.x * -9.80665f,
                                                        accelSample.y * -9.80665f,
                                                        accelSample.z * -9.80665f);
                        }];
                    });
                }
                break;
                
            case LI_MOTION_TYPE_GYRO:
                [controller.gyroTimer invalidate];
                controller.gyroTimer = nil;
                
                if (reportRateHz && controller.gamepad.motion.hasRotationRate) {
                    // Reset the last motion sample
                    GCRotationRate emptyGyroSample = {};
                    controller.lastGyroSample = emptyGyroSample;
                    
                    dispatch_sync(dispatch_get_main_queue(), ^{
                        controller.gyroTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 / reportRateHz repeats:YES block:^(NSTimer *timer) {
                            // Don't send duplicate samples
                            GCRotationRate lastGyroSample = controller.lastGyroSample;
                            GCRotationRate gyroSample = controller.gamepad.motion.rotationRate;
                            if (memcmp(&gyroSample, &lastGyroSample, sizeof(gyroSample)) == 0) {
                                return;
                            }
                            controller.lastGyroSample = gyroSample;
                            
                            // Convert rad/s to deg/s
                            LiSendControllerMotionEvent((uint8_t)controllerNumber,
                                                        LI_MOTION_TYPE_GYRO,
                                                        gyroSample.x * 57.2957795f,
                                                        gyroSample.z * 57.2957795f,
                                                        gyroSample.y * -57.2957795f);
                        }];
                    });
                }
                break;
        }
        
        // Set the motion sensor state if they require manual activation
        if (controller.gamepad.motion.sensorsRequireManualActivation) {
            if (controller.gyroTimer || controller.accelTimer) {
                controller.gamepad.motion.sensorsActive = YES;
            }
            else {
                controller.gamepad.motion.sensorsActive = NO;
            }
        }
    }
}

-(void) setControllerLed:(uint16_t)controllerNumber r:(uint8_t)r g:(uint8_t)g b:(uint8_t)b {
    [ControllerSupport noteHostControllerFeature:@"lightbar" supported:YES host:_hostUUID];
    if (@available(iOS 14.0, tvOS 14.0, *)) {
        Controller* controller = [_controllers objectForKey:[NSNumber numberWithInteger:controllerNumber]];
        if (controller == nil) {
            // No connected controller for this player
            return;
        }
        
        if (controller.gamepad.light == nil) {
            // No LED control supported for this controller
            return;
        }
        
        controller.gamepad.light.color = [[GCColor alloc] initWithRed:(r / 255.0f) green:(g / 255.0f) blue:(b / 255.0f)];
    }
}

#pragma mark - DualSense adaptive triggers (Starlight)

// The PC sends the effect the game asked for in the DualSense's own format: an effect type and its
// 10 parameter bytes. Apple's API offers feedback, weapon and vibration modes (positional ones on
// iOS 15.4+), so each DualSense effect is played with the closest of those.

static float ATClamp(float value) {
    return value < 0 ? 0 : (value > 1 ? 1 : value);
}

static uint16_t ATZones16(const uint8_t* p) {
    return (uint16_t)(p[0] | (p[1] << 8));
}

static uint32_t ATZones32(const uint8_t* p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

// First and last zone (0…9) set in a bit field, as 0…1 positions
static BOOL ATZoneRange(uint16_t zones, float* start, float* end) {
    int first = -1, last = -1;
    for (int i = 0; i < 10; i++) {
        if (zones & (1 << i)) {
            if (first < 0) first = i;
            last = i;
        }
    }
    if (first < 0) {
        return NO;
    }
    *start = first / 9.0f;
    *end = last / 9.0f;
    return YES;
}

API_AVAILABLE(ios(14.5), tvos(14.5))
static void ATApplyEffect(GCDualSenseAdaptiveTrigger* trigger, uint8_t type, NSData* data) {
    if (data.length < DS_EFFECT_PAYLOAD_SIZE) {
        [trigger setModeOff];
        return;
    }
    const uint8_t* p = data.bytes;
    
    switch (type) {
        case 0x01: // Simple feedback (resistance from a position): position, strength (0-255)
            if (p[1] == 0) {
                [trigger setModeOff];
            }
            else {
                [trigger setModeFeedbackWithStartPosition:ATClamp(p[0] / 255.0f) resistiveStrength:ATClamp(p[1] / 255.0f)];
            }
            break;
            
        case 0x02: // Simple weapon (a section that gives way): start, end, strength (0-255)
        case 0x12: { // Limited weapon: start, end, strength (0-10)
            float strength = type == 0x02 ? p[2] / 255.0f : p[2] / 10.0f;
            float start = ATClamp(p[0] / 255.0f);
            float end = ATClamp(p[1] / 255.0f);
            if (strength <= 0 || end <= start) {
                [trigger setModeOff];
            }
            else {
                [trigger setModeWeaponWithStartPosition:start endPosition:end resistiveStrength:ATClamp(strength)];
            }
            break;
        }
            
        case 0x06: // Simple vibration: frequency, amplitude, position
            if (p[1] == 0 || p[0] == 0) {
                [trigger setModeOff];
            }
            else {
                [trigger setModeVibrationWithStartPosition:ATClamp(p[2] / 255.0f) amplitude:ATClamp(p[1] / 255.0f) frequency:ATClamp(p[0] / 255.0f)];
            }
            break;
            
        case 0x11: // Limited feedback: position, strength (0-10)
            if (p[1] == 0) {
                [trigger setModeOff];
            }
            else {
                [trigger setModeFeedbackWithStartPosition:ATClamp(p[0] / 255.0f) resistiveStrength:ATClamp(p[1] / 10.0f)];
            }
            break;
            
        case 0x21: { // Feedback: active zones (16 bits), 3-bit strength per zone (32 bits)
            uint16_t active = ATZones16(p);
            uint32_t strengths = ATZones32(p + 2);
            if (active == 0) {
                [trigger setModeOff];
                break;
            }
            if (@available(iOS 15.4, tvOS 15.4, *)) {
                GCDualSenseAdaptiveTriggerPositionalResistiveStrengths values = {{0}};
                for (int i = 0; i < 10; i++) {
                    if (active & (1 << i)) {
                        values.values[i] = (((strengths >> (3 * i)) & 7) + 1) / 8.0f;
                    }
                }
                [trigger setModeFeedbackWithResistiveStrengths:values];
            }
            else {
                for (int i = 0; i < 10; i++) {
                    if (active & (1 << i)) {
                        [trigger setModeFeedbackWithStartPosition:i / 9.0f resistiveStrength:(((strengths >> (3 * i)) & 7) + 1) / 8.0f];
                        break;
                    }
                }
            }
            break;
        }
            
        case 0x22: // Bow: start/end zones, strength (3 bits) | snap force (3 bits)
        case 0x25: { // Weapon: start/end zones, strength - 1
            float start, end;
            if (!ATZoneRange(ATZones16(p), &start, &end) || end <= start) {
                [trigger setModeOff];
                break;
            }
            float strength = ((p[2] & 7) + 1) / 8.0f;
            [trigger setModeWeaponWithStartPosition:start endPosition:end resistiveStrength:strength];
            break;
        }
            
        case 0x23: // Galloping: start/end zones, feet, frequency
        case 0x27: { // Machine: start/end zones, amplitudes A/B, frequency, period
            float start, end;
            if (!ATZoneRange(ATZones16(p), &start, &end) || p[3] == 0) {
                [trigger setModeOff];
                break;
            }
            float amplitude = type == 0x27 ? MAX(p[2] & 7, (p[2] >> 3) & 7) / 7.0f : 0.6f;
            if (amplitude <= 0) {
                [trigger setModeOff];
                break;
            }
            [trigger setModeVibrationWithStartPosition:start amplitude:ATClamp(amplitude) frequency:ATClamp(p[3] / 255.0f)];
            break;
        }
            
        case 0x26: { // Vibration: active zones, 3-bit amplitude per zone, frequency at byte 8
            uint16_t active = ATZones16(p);
            uint32_t amplitudes = ATZones32(p + 2);
            float frequency = ATClamp(p[8] / 255.0f);
            if (active == 0 || p[8] == 0) {
                [trigger setModeOff];
                break;
            }
            if (@available(iOS 15.4, tvOS 15.4, *)) {
                GCDualSenseAdaptiveTriggerPositionalAmplitudes values = {{0}};
                for (int i = 0; i < 10; i++) {
                    if (active & (1 << i)) {
                        values.values[i] = (((amplitudes >> (3 * i)) & 7) + 1) / 8.0f;
                    }
                }
                [trigger setModeVibrationWithAmplitudes:values frequency:frequency];
            }
            else {
                for (int i = 0; i < 10; i++) {
                    if (active & (1 << i)) {
                        [trigger setModeVibrationWithStartPosition:i / 9.0f amplitude:(((amplitudes >> (3 * i)) & 7) + 1) / 8.0f frequency:frequency];
                        break;
                    }
                }
            }
            break;
        }
            
        case 0x00:
        case 0x05: // Off
        default:
            [trigger setModeOff];
            break;
    }
}

// Plays the game's effects on a DualSense (or turns them off), on the main thread
-(void) applyAdaptiveTriggers:(Controller*)controller off:(BOOL)off
{
    if (@available(iOS 14.5, tvOS 14.5, *)) {
        GCExtendedGamepad* gamepad = controller.gamepad.extendedGamepad;
        if (![gamepad isKindOfClass:[GCDualSenseGamepad class]]) {
            return;
        }
        GCDualSenseGamepad* dualSense = (GCDualSenseGamepad*)gamepad;
        if (off || controller.adaptiveLeft == nil) {
            [dualSense.leftTrigger setModeOff];
        }
        else {
            ATApplyEffect(dualSense.leftTrigger, controller.adaptiveTypeLeft, controller.adaptiveLeft);
        }
        if (off || controller.adaptiveRight == nil) {
            [dualSense.rightTrigger setModeOff];
        }
        else {
            ATApplyEffect(dualSense.rightTrigger, controller.adaptiveTypeRight, controller.adaptiveRight);
        }
    }
}

-(void) setAdaptiveTriggers:(uint16_t)controllerNumber eventFlags:(uint8_t)eventFlags typeLeft:(uint8_t)typeLeft left:(NSData*)left typeRight:(uint8_t)typeRight right:(NSData*)right
{
    [ControllerSupport noteHostControllerFeature:@"adaptiveTriggers" supported:YES host:_hostUUID];
    
    dispatch_async(dispatch_get_main_queue(), ^{
        Controller* controller = [self->_controllers objectForKey:[NSNumber numberWithInteger:controllerNumber]];
        if (controller == nil) {
            return;
        }
        // No trigger named: both are meant
        BOOL both = (eventFlags & (DS_EFFECT_LEFT_TRIGGER | DS_EFFECT_RIGHT_TRIGGER)) == 0;
        if (both || (eventFlags & DS_EFFECT_LEFT_TRIGGER)) {
            controller.adaptiveTypeLeft = typeLeft;
            controller.adaptiveLeft = left;
        }
        if (both || (eventFlags & DS_EFFECT_RIGHT_TRIGGER)) {
            controller.adaptiveTypeRight = typeRight;
            controller.adaptiveRight = right;
        }
        [self applyAdaptiveTriggers:controller off:self->_adaptiveSuspended];
    });
}

-(void) setAdaptiveTriggersSuspended:(BOOL)suspended
{
    if (_adaptiveSuspended == suspended) {
        return;
    }
    _adaptiveSuspended = suspended;
    for (Controller* controller in [_controllers allValues]) {
        [self applyAdaptiveTriggers:controller off:suspended];
    }
}

// Triggers back to normal (stream over, or the controller is going away)
-(void) resetAdaptiveTriggers:(Controller*)controller
{
    [self applyAdaptiveTriggers:controller off:YES];
    controller.adaptiveLeft = nil;
    controller.adaptiveRight = nil;
}

#pragma mark - Controller kinds and what PCs support (Starlight)

+(NSString*) kindForController:(GCController*)controller
{
    if (@available(iOS 14.5, tvOS 14.5, *)) {
        if ([controller.extendedGamepad isKindOfClass:[GCDualSenseGamepad class]]) {
            return @"dualsense";
        }
    }
    if ([controller.extendedGamepad isKindOfClass:[GCDualShockGamepad class]]) {
        return @"dualshock";
    }
    if ([controller.extendedGamepad isKindOfClass:[GCXboxGamepad class]]) {
        return @"xbox";
    }
    NSString* names = [NSString stringWithFormat:@"%@ %@", controller.productCategory ?: @"", controller.vendorName ?: @""].lowercaseString;
    if ([names containsString:@"switch"] || [names containsString:@"joy-con"] || [names containsString:@"nintendo"] || [names containsString:@"pro controller"]) {
        return @"switch";
    }
    if ([names containsString:@"dualsense"]) {
        return @"dualsense";
    }
    if ([names containsString:@"dualshock"]) {
        return @"dualshock";
    }
    if ([names containsString:@"xbox"]) {
        return @"xbox";
    }
    return @"generic";
}

+(void) noteHostControllerFeature:(NSString*)feature supported:(BOOL)supported host:(NSString*)hostUUID
{
    if (hostUUID.length == 0 || feature.length == 0) {
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
        NSMutableDictionary* all = [[defaults dictionaryForKey:@"StarlightHostControllerFeatures"] mutableCopy] ?: [NSMutableDictionary dictionary];
        NSMutableDictionary* host = [all[hostUUID] mutableCopy] ?: [NSMutableDictionary dictionary];
        if ([host[feature] isEqual:@(supported)]) {
            return;
        }
        host[feature] = @(supported);
        all[hostUUID] = host;
        [defaults setObject:all forKey:@"StarlightHostControllerFeatures"];
    });
}

-(void) updateLeftStick:(Controller*)controller x:(short)x y:(short)y
{
    @synchronized(controller) {
        controller.lastLeftStickX = x;
        controller.lastLeftStickY = y;
    }
}

-(void) updateRightStick:(Controller*)controller x:(short)x y:(short)y
{
    @synchronized(controller) {
        controller.lastRightStickX = x;
        controller.lastRightStickY = y;
    }
}

-(void) updateLeftTrigger:(Controller*)controller left:(unsigned char)left
{
    @synchronized(controller) {
        controller.lastLeftTrigger = left;
    }
}

-(void) updateRightTrigger:(Controller*)controller right:(unsigned char)right
{
    @synchronized(controller) {
        controller.lastRightTrigger = right;
    }
}

-(void) updateTriggers:(Controller*) controller left:(unsigned char)left right:(unsigned char)right
{
    @synchronized(controller) {
        controller.lastLeftTrigger = left;
        controller.lastRightTrigger = right;
    }
}

-(void) handleSpecialCombosReleased:(Controller*)controller releasedButtons:(int)releasedButtons
{
    if ((controller.emulatingButtonFlags & EMULATING_SELECT) && (releasedButtons & (LB_FLAG | PLAY_FLAG))) {
        controller.lastButtonFlags &= ~BACK_FLAG;
        controller.emulatingButtonFlags &= ~EMULATING_SELECT;
    }
    
    if (controller.emulatingButtonFlags & EMULATING_SPECIAL) {
        // If Select is emulated, we use RB+Start to emulate special, otherwise we use Start+Select
        if (controller.supportedEmulationFlags & EMULATING_SELECT) {
            if (releasedButtons & (RB_FLAG | PLAY_FLAG)) {
                controller.lastButtonFlags &= ~SPECIAL_FLAG;
                controller.emulatingButtonFlags &= ~EMULATING_SPECIAL;
            }
        }
        else {
            if (releasedButtons & (BACK_FLAG | PLAY_FLAG)) {
                controller.lastButtonFlags &= ~SPECIAL_FLAG;
                controller.emulatingButtonFlags &= ~EMULATING_SPECIAL;
            }
        }
    }
}

-(void) handleSpecialCombosPressed:(Controller*)controller pressedButtons:(int)pressedButtons
{
    // Special button combos for select and special
    if (controller.lastButtonFlags & PLAY_FLAG) {
        // If LB and start are down, trigger select
        if (controller.lastButtonFlags & LB_FLAG) {
            if (controller.supportedEmulationFlags & EMULATING_SELECT) {
                controller.lastButtonFlags |= BACK_FLAG;
                controller.lastButtonFlags &= ~(pressedButtons & (PLAY_FLAG | LB_FLAG));
                controller.emulatingButtonFlags |= EMULATING_SELECT;
            }
        }
        else if (controller.supportedEmulationFlags & EMULATING_SPECIAL) {
            // If Select is emulated too, use RB+Start to emulate special
            if (controller.supportedEmulationFlags & EMULATING_SELECT) {
                if (controller.lastButtonFlags & RB_FLAG) {
                    controller.lastButtonFlags |= SPECIAL_FLAG;
                    controller.lastButtonFlags &= ~(pressedButtons & (PLAY_FLAG | RB_FLAG));
                    controller.emulatingButtonFlags |= EMULATING_SPECIAL;
                }
            }
            else {
                // If Select is physical, use Start+Select to emulate special
                if (controller.lastButtonFlags & BACK_FLAG) {
                    controller.lastButtonFlags |= SPECIAL_FLAG;
                    controller.lastButtonFlags &= ~(pressedButtons & (PLAY_FLAG | BACK_FLAG));
                    controller.emulatingButtonFlags |= EMULATING_SPECIAL;
                }
            }
        }
    }
}

-(void) updateButtonFlags:(Controller*)controller flags:(int)flags
{
    @synchronized(controller) {
        controller.lastButtonFlags = flags;
        
        // This must be called before handleSpecialCombosPressed
        // because we clear the original button flags there
        int releasedButtons = (controller.lastButtonFlags ^ flags) & ~flags;
        int pressedButtons = (controller.lastButtonFlags ^ flags) & flags;
        
        [self handleSpecialCombosReleased:controller releasedButtons:releasedButtons];
        
        [self handleSpecialCombosPressed:controller pressedButtons:pressedButtons];
    }
}

-(void) setButtonFlag:(Controller*)controller flags:(int)flags
{
    @synchronized(controller) {
        controller.lastButtonFlags |= flags;
        [self handleSpecialCombosPressed:controller pressedButtons:flags];
    }
}

-(void) clearButtonFlag:(Controller*)controller flags:(int)flags
{
    @synchronized(controller) {
        controller.lastButtonFlags &= ~flags;
        [self handleSpecialCombosReleased:controller releasedButtons:flags];
    }
}

-(uint16_t) getActiveGamepadMask
{
    return (_multiController ? _controllerNumbers : 1) | (_oscEnabled ? 1 : 0);
}

// Starlight: holding Start alone for a second toggles the stream menu; a shorter press is sent to the PC
// as a Start tap when it's released. Start pressed together with other buttons goes to the PC straight away.
// Start+Select tapped together sends Guide to the PC.
// Returns the button flags to send to the PC (Start, and Select in the Guide combo, are held back meanwhile).
-(int) handleMenuCombo:(Controller*)controller flags:(int)flags
{
    if (![_delegate respondsToSelector:@selector(streamMenuRequested)]) {
        return flags;
    }
    
    BOOL startDown = (flags & PLAY_FLAG) != 0;
    int others = flags & ~PLAY_FLAG;
    
    // Start+Select: Guide when both are released (cancels a Start hold in progress)
    if (startDown && (flags & BACK_FLAG) && !controller.guideComboActive && !controller.startPassThrough && !controller.comboFired) {
        controller.guideComboActive = YES;
        if (controller.comboActive) {
            controller.comboActive = NO;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self cancelMenuHold:controller];
            });
        }
    }
    if (controller.guideComboActive) {
        if (!(flags & PLAY_FLAG) && !(flags & BACK_FLAG)) {
            controller.guideComboActive = NO;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self sendGuideTap:controller];
            });
        }
        return flags & ~(PLAY_FLAG | BACK_FLAG);
    }
    
    // Start already on its way to the PC (pressed with other buttons): until it's released
    if (controller.startPassThrough) {
        if (!startDown) {
            controller.startPassThrough = NO;
        }
        return flags;
    }
    
    // Start held alone
    if (controller.comboActive) {
        if (!startDown) {
            controller.comboActive = NO;
            BOOL fired = controller.comboFired;
            controller.comboFired = NO;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self cancelMenuHold:controller];
                if (!fired) {
                    [self sendStartTap:controller];
                }
            });
            return flags;
        }
        if (others != 0 && !controller.comboFired) {
            // Another button joined in: it's a normal Start press for the game
            controller.comboActive = NO;
            controller.startPassThrough = YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self cancelMenuHold:controller];
            });
            return flags;
        }
        return flags & ~PLAY_FLAG;
    }
    
    if (startDown) {
        if (others != 0) {
            controller.startPassThrough = YES;
            return flags;
        }
        controller.comboActive = YES;
        controller.comboFired = NO;
        dispatch_async(dispatch_get_main_queue(), ^{
            [controller.comboTimer invalidate];
            controller.comboStart = CACurrentMediaTime();
            controller.comboShowedHold = NO;
            // Ticks through the hold: after a short grace (so a tap for the game shows nothing) the
            // ••• button stretches as if pulled from the edge, and at one second it opens into the menu
            controller.comboTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 / 60.0 repeats:YES block:^(NSTimer* timer) {
                if (!controller.comboActive || controller.comboFired) {
                    [timer invalidate];
                    return;
                }
                CFTimeInterval elapsed = CACurrentMediaTime() - controller.comboStart;
                if (elapsed >= 1.0) {
                    [timer invalidate];
                    controller.comboTimer = nil;
                    controller.comboFired = YES;
                    controller.comboShowedHold = NO;
                    [self->_delegate streamMenuRequested];
                    return;
                }
                BOOL menuOpen = [self->_delegate respondsToSelector:@selector(streamMenuVisible)] && [self->_delegate streamMenuVisible];
                CGFloat progress = (elapsed - 0.15) / 0.85;
                if (!menuOpen && progress > 0 && [self->_delegate respondsToSelector:@selector(streamMenuHoldProgress:)]) {
                    controller.comboShowedHold = YES;
                    [self->_delegate streamMenuHoldProgress:progress];
                }
            }];
        });
        return flags & ~PLAY_FLAG;
    }
    return flags;
}

// Starlight: holding Select alone for a second opens the keyboard (with the same stretch as the menu's ball,
// from the bottom centre); a shorter press reaches the PC as a Select tap when it's released. Select with
// other buttons goes to the PC straight away; Start+Select stays the Guide combo.
-(int) handleKeyboardCombo:(Controller*)controller flags:(int)flags
{
    if (![_delegate respondsToSelector:@selector(keyboardRequested)]) {
        return flags;
    }
    BOOL menuOpen = [_delegate respondsToSelector:@selector(streamMenuVisible)] && [_delegate streamMenuVisible];
    BOOL keyboardOpen = [_delegate respondsToSelector:@selector(controllerKeyboardVisible)] && [_delegate controllerKeyboardVisible];
    
    // Start joined in (Guide combo) or a screen of ours took over: the hold is off, with no tap
    if (controller.guideComboActive || menuOpen || keyboardOpen) {
        if (controller.selectComboActive) {
            controller.selectComboActive = NO;
            controller.selectComboFired = NO;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self cancelKeyboardHold:controller];
            });
        }
        return flags;
    }
    
    BOOL selectDown = (flags & BACK_FLAG) != 0;
    int others = flags & ~BACK_FLAG;
    
    if (controller.selectPassThrough) {
        if (!selectDown) {
            controller.selectPassThrough = NO;
        }
        return flags;
    }
    
    if (controller.selectComboActive) {
        if (!selectDown) {
            controller.selectComboActive = NO;
            BOOL fired = controller.selectComboFired;
            controller.selectComboFired = NO;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self cancelKeyboardHold:controller];
                if (!fired) {
                    [self sendSelectTap:controller];
                }
            });
            return flags;
        }
        if (others != 0 && !controller.selectComboFired) {
            controller.selectComboActive = NO;
            controller.selectPassThrough = YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self cancelKeyboardHold:controller];
            });
            return flags;
        }
        return flags & ~BACK_FLAG;
    }
    
    if (selectDown) {
        if (others != 0) {
            controller.selectPassThrough = YES;
            return flags;
        }
        controller.selectComboActive = YES;
        controller.selectComboFired = NO;
        dispatch_async(dispatch_get_main_queue(), ^{
            [controller.selectComboTimer invalidate];
            controller.selectComboStart = CACurrentMediaTime();
            controller.selectComboShowedHold = NO;
            controller.selectComboTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 / 60.0 repeats:YES block:^(NSTimer* timer) {
                if (!controller.selectComboActive || controller.selectComboFired) {
                    [timer invalidate];
                    return;
                }
                CFTimeInterval elapsed = CACurrentMediaTime() - controller.selectComboStart;
                if (elapsed >= 1.0) {
                    [timer invalidate];
                    controller.selectComboTimer = nil;
                    controller.selectComboFired = YES;
                    controller.selectComboShowedHold = NO;
                    [self->_delegate keyboardRequested];
                    return;
                }
                CGFloat progress = (elapsed - 0.15) / 0.85;
                if (progress > 0 && [self->_delegate respondsToSelector:@selector(keyboardHoldProgress:)]) {
                    controller.selectComboShowedHold = YES;
                    [self->_delegate keyboardHoldProgress:progress];
                }
            }];
        });
        return flags & ~BACK_FLAG;
    }
    return flags;
}

// Called on the main queue: a Select hold that ended before the keyboard opened shrinks the ball back
-(void) cancelKeyboardHold:(Controller*)controller
{
    [controller.selectComboTimer invalidate];
    controller.selectComboTimer = nil;
    if (controller.selectComboShowedHold) {
        controller.selectComboShowedHold = NO;
        if ([_delegate respondsToSelector:@selector(keyboardHoldCancelled)]) {
            [_delegate keyboardHoldCancelled];
        }
    }
}

// Called on the main queue: a short Select press, sent once it's clear it wasn't a hold
-(void) sendSelectTap:(Controller*)controller
{
    controller.selectTapInProgress = YES;
    [self updateFinished:controller];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        controller.selectTapInProgress = NO;
        [self updateFinished:controller];
    });
}

// While the controller keyboard is open, the controller types on it. Returns YES if it consumed the input.
-(BOOL) handleKeyboardNavigation:(Controller*)controller flags:(int)flags leftTrigger:(uint8_t)leftTrigger rightTrigger:(uint8_t)rightTrigger stickX:(short)stickX stickY:(short)stickY
{
    BOOL visible = [_delegate respondsToSelector:@selector(controllerKeyboardVisible)] && [_delegate controllerKeyboardVisible];
    if (!visible) {
        controller.keyboardWasVisible = NO;
        return NO;
    }
    BOOL l2 = leftTrigger > 128;
    BOOL r2 = rightTrigger > 128;
    if (!controller.keyboardWasVisible) {
        // Just opened: what's already held doesn't count
        controller.keyboardWasVisible = YES;
        controller.keyboardPrevFlags = flags;
        controller.keyboardPrevL2 = l2;
        controller.keyboardPrevR2 = r2;
        controller.keyboardStickXDirection = 0;
        controller.keyboardStickYDirection = 0;
        return YES;
    }
    int pressed = flags & ~controller.keyboardPrevFlags;
    int released = controller.keyboardPrevFlags & ~flags;
    controller.keyboardPrevFlags = flags;
    
    // By position, whatever the A/B swap setting maps them to: bottom types, right closes, left deletes,
    // top dictates while held
    int bottomFlag = _swapABXYButtons ? B_FLAG : A_FLAG;
    int rightFlag = _swapABXYButtons ? A_FLAG : B_FLAG;
    int leftFlag = _swapABXYButtons ? Y_FLAG : X_FLAG;
    int topFlag = _swapABXYButtons ? X_FLAG : Y_FLAG;
    
    NSMutableArray<NSString*>* actions = [NSMutableArray array];
    if (pressed & UP_FLAG) [actions addObject:@"up"];
    if (pressed & DOWN_FLAG) [actions addObject:@"down"];
    if (pressed & LEFT_FLAG) [actions addObject:@"left"];
    if (pressed & RIGHT_FLAG) [actions addObject:@"right"];
    if (pressed & bottomFlag) [actions addObject:@"type"];
    if (pressed & leftFlag) [actions addObject:@"delete"];
    if (pressed & rightFlag) [actions addObject:@"close"];
    if (pressed & PLAY_FLAG) [actions addObject:@"enter"];
    if (pressed & topFlag) [actions addObject:@"dictateBegin"];
    if (released & topFlag) [actions addObject:@"dictateEnd"];
    if (r2 && !controller.keyboardPrevR2) [actions addObject:@"shift"];
    if (l2 && !controller.keyboardPrevL2) [actions addObject:@"symbols"];
    controller.keyboardPrevL2 = l2;
    controller.keyboardPrevR2 = r2;
    
    int directionY = stickY > 16000 ? 1 : (stickY < -16000 ? -1 : 0);
    if (directionY != controller.keyboardStickYDirection) {
        controller.keyboardStickYDirection = directionY;
        if (directionY == 1) [actions addObject:@"up"];
        else if (directionY == -1) [actions addObject:@"down"];
    }
    int directionX = stickX > 16000 ? 1 : (stickX < -16000 ? -1 : 0);
    if (directionX != controller.keyboardStickXDirection) {
        controller.keyboardStickXDirection = directionX;
        if (directionX == 1) [actions addObject:@"right"];
        else if (directionX == -1) [actions addObject:@"left"];
    }
    
    if (actions.count > 0 && [_delegate respondsToSelector:@selector(controllerKeyboardAction:)]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            for (NSString* action in actions) {
                [self->_delegate controllerKeyboardAction:action];
            }
        });
    }
    return YES;
}

// Called on the main queue: a Start hold that ended before the menu opened springs the ••• button back
-(void) cancelMenuHold:(Controller*)controller
{
    [controller.comboTimer invalidate];
    controller.comboTimer = nil;
    if (controller.comboShowedHold) {
        controller.comboShowedHold = NO;
        if ([_delegate respondsToSelector:@selector(streamMenuHoldCancelled)]) {
            [_delegate streamMenuHoldCancelled];
        }
    }
}

// Called on the main queue: a short Start press, sent to the PC once it's clear it wasn't a hold
-(void) sendStartTap:(Controller*)controller
{
    if ([_delegate respondsToSelector:@selector(streamMenuVisible)] && [_delegate streamMenuVisible]) {
        return;
    }
    controller.startTapInProgress = YES;
    [self updateFinished:controller];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        controller.startTapInProgress = NO;
        [self updateFinished:controller];
    });
}

// Called on the main queue
-(void) sendGuideTap:(Controller*)controller
{
    if ([_delegate respondsToSelector:@selector(streamMenuVisible)] && [_delegate streamMenuVisible]) {
        return;
    }
    controller.guideTapInProgress = YES;
    [self updateFinished:controller];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        controller.guideTapInProgress = NO;
        [self updateFinished:controller];
    });
}

// While the stream menu is open the controller drives it and nothing reaches the PC.
// Returns YES if the input was consumed by the menu.
-(BOOL) handleMenuNavigation:(Controller*)controller flags:(int)flags stickX:(short)stickX stickY:(short)stickY
{
    BOOL visible = [_delegate respondsToSelector:@selector(streamMenuVisible)] && [_delegate streamMenuVisible];
    if (!visible) {
        if (controller.menuWasVisible) {
            controller.menuWasVisible = NO;
        }
        return NO;
    }
    
    if (!controller.menuWasVisible) {
        // Just opened: buttons already held don't count as presses, and the PC sees everything released
        controller.menuWasVisible = YES;
        controller.menuPrevFlags = flags;
        controller.menuStickDirection = 0;
        controller.menuStickXDirection = 0;
        return YES;
    }
    
    int pressed = flags & ~controller.menuPrevFlags;
    controller.menuPrevFlags = flags;
    
    // Bottom face button confirms, right face button goes back (whatever the A/B swap setting maps them to)
    int confirmFlag = _swapABXYButtons ? B_FLAG : A_FLAG;
    int backFlag = _swapABXYButtons ? A_FLAG : B_FLAG;
    
    NSString* action = nil;
    if (pressed & UP_FLAG) {
        action = @"up";
    }
    else if (pressed & DOWN_FLAG) {
        action = @"down";
    }
    else if (pressed & LEFT_FLAG) {
        action = @"left";
    }
    else if (pressed & RIGHT_FLAG) {
        action = @"right";
    }
    else if (pressed & confirmFlag) {
        action = @"select";
    }
    else if (pressed & backFlag) {
        action = @"back";
    }
    
    // Left stick acts like the D-pad (one step per push)
    int direction = stickY > 16000 ? 1 : (stickY < -16000 ? -1 : 0);
    if (direction != controller.menuStickDirection) {
        controller.menuStickDirection = direction;
        if (direction == 1 && action == nil) {
            action = @"up";
        }
        else if (direction == -1 && action == nil) {
            action = @"down";
        }
    }
    int directionX = stickX > 16000 ? 1 : (stickX < -16000 ? -1 : 0);
    if (directionX != controller.menuStickXDirection) {
        controller.menuStickXDirection = directionX;
        if (directionX == 1 && action == nil) {
            action = @"right";
        }
        else if (directionX == -1 && action == nil) {
            action = @"left";
        }
    }
    
    if (action != nil && [_delegate respondsToSelector:@selector(streamMenuNavigate:)]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self->_delegate streamMenuNavigate:action];
        });
    }
    return YES;
}

-(void) updateFinished:(Controller*)controller
{
    BOOL exitRequested = NO;
    
    [_controllerStreamLock lock];
    @synchronized(controller) {
        // Handle Start+Select+L1+R1 gamepad quit combo
        if (controller.lastButtonFlags == (PLAY_FLAG | BACK_FLAG | LB_FLAG | RB_FLAG)) {
            controller.lastButtonFlags = 0;
            exitRequested = YES;
        }
        
        // Only send controller events if we successfully reported controller arrival
        if ([self reportControllerArrival:controller]) {
            uint32_t buttonFlags = controller.lastButtonFlags;
            uint8_t leftTrigger = controller.lastLeftTrigger;
            uint8_t rightTrigger = controller.lastRightTrigger;
            int16_t leftStickX = controller.lastLeftStickX;
            int16_t leftStickY = controller.lastLeftStickY;
            int16_t rightStickX = controller.lastRightStickX;
            int16_t rightStickY = controller.lastRightStickY;
            
            // If this is merged with another controller, combine the inputs
            if (controller.mergedWithController) {
                buttonFlags |= controller.mergedWithController.lastButtonFlags;
                leftTrigger = MAX(leftTrigger, controller.mergedWithController.lastLeftTrigger);
                rightTrigger = MAX(rightTrigger, controller.mergedWithController.lastRightTrigger);
                leftStickX = MAX_MAGNITUDE(leftStickX, controller.mergedWithController.lastLeftStickX);
                leftStickY = MAX_MAGNITUDE(leftStickY, controller.mergedWithController.lastLeftStickY);
                rightStickX = MAX_MAGNITUDE(rightStickX, controller.mergedWithController.lastRightStickX);
                rightStickY = MAX_MAGNITUDE(rightStickY, controller.mergedWithController.lastRightStickY);
            }
            
            // Starlight: stream menu and keyboard combos, then menu or keyboard navigation
            BOOL anyInput = buttonFlags != 0 || leftTrigger > 30 || rightTrigger > 30 ||
                            abs(leftStickX) > 8000 || abs(leftStickY) > 8000 || abs(rightStickX) > 8000 || abs(rightStickY) > 8000;
            // (the on-screen controller is touch, so it doesn't count)
            CFTimeInterval now = CACurrentMediaTime();
            if (anyInput && controller != _oscController && now - _lastControllerUsedNotice > 0.5 &&
                [_delegate respondsToSelector:@selector(controllerUsed)]) {
                _lastControllerUsedNotice = now;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self->_delegate controllerUsed];
                });
            }
            buttonFlags = [self handleMenuCombo:controller flags:buttonFlags];
            buttonFlags = [self handleKeyboardCombo:controller flags:buttonFlags];
            if (controller.guideTapInProgress) {
                buttonFlags |= SPECIAL_FLAG;
            }
            if (controller.startTapInProgress) {
                buttonFlags |= PLAY_FLAG;
            }
            if (controller.selectTapInProgress) {
                buttonFlags |= BACK_FLAG;
            }
            if ([self handleMenuNavigation:controller flags:buttonFlags stickX:leftStickX stickY:leftStickY] ||
                [self handleKeyboardNavigation:controller flags:buttonFlags leftTrigger:leftTrigger rightTrigger:rightTrigger stickX:leftStickX stickY:leftStickY]) {
                buttonFlags = 0;
                leftTrigger = rightTrigger = 0;
                leftStickX = leftStickY = rightStickX = rightStickY = 0;
            }
            
            // Player 1 is always present for OSC
            LiSendMultiControllerEvent(_multiController ? controller.playerIndex : 0, [self getActiveGamepadMask],
                                       buttonFlags, leftTrigger, rightTrigger,
                                       leftStickX, leftStickY, rightStickX, rightStickY);
        }
    }
    [_controllerStreamLock unlock];
    
    if (exitRequested) {
        // Invoke the delegate callback on the main thread
        dispatch_async(dispatch_get_main_queue(), ^{
            [self->_delegate streamExitRequested];
        });
    }
}

+(BOOL) hasKeyboardOrMouse {
    if (@available(iOS 14.0, tvOS 14.0, *)) {
        return GCMouse.mice.count > 0 || GCKeyboard.coalescedKeyboard != nil;
    }
    else {
        return NO;
    }
}

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

-(void) unregisterControllerCallbacks:(GCController*) controller
{
    if (controller != NULL) {
        controller.controllerPausedHandler = NULL;
        
        if (controller.extendedGamepad != NULL) {
            // Re-enable system gestures on the gamepad buttons now
            if (@available(iOS 14.0, tvOS 14.0, *)) {
                for (GCControllerElement* element in controller.physicalInputProfile.allElements) {
                    element.preferredSystemGestureState = GCSystemGestureStateEnabled;
                }
            }
            
            controller.extendedGamepad.valueChangedHandler = NULL;
        }
    }
}

-(void) initializeControllerHaptics:(Controller*) controller
{
    controller.lowFreqMotor = [HapticContext createContextForLowFreqMotor:controller.gamepad];
    controller.highFreqMotor = [HapticContext createContextForHighFreqMotor:controller.gamepad];
    controller.leftTriggerMotor = [HapticContext createContextForLeftTrigger:controller.gamepad];
    controller.rightTriggerMotor = [HapticContext createContextForRightTrigger:controller.gamepad];
}

-(void) cleanupControllerHaptics:(Controller*) controller
{
    [controller.lowFreqMotor cleanup];
    [controller.highFreqMotor cleanup];
    [controller.leftTriggerMotor cleanup];
    [controller.rightTriggerMotor cleanup];
}

-(void) cleanupControllerMotion:(Controller*) controller
{
    if (@available(iOS 14.0, tvOS 14.0, *)) {
        // Stop sensor sampling timers
        [controller.gyroTimer invalidate];
        [controller.accelTimer invalidate];
        
        // Disable motion sensors if they require manual activation
        if (controller.gamepad && controller.gamepad.motion && controller.gamepad.motion.sensorsRequireManualActivation) {
            controller.gamepad.motion.sensorsActive = NO;
        }
    }
}

-(void) initializeControllerBattery:(Controller*) controller
{
    if (@available(iOS 14.0, tvOS 14.0, *)) {
        if (controller.gamepad.battery) {
            // Poll for updated battery status every 30 seconds
            controller.batteryTimer = [NSTimer scheduledTimerWithTimeInterval:30 repeats:YES block:^(NSTimer *timer) {
                if (controller.lastBatteryState != controller.gamepad.battery.batteryState ||
                    controller.lastBatteryLevel != controller.gamepad.battery.batteryLevel) {
                    uint8_t batteryState;
                    
                    switch (controller.gamepad.battery.batteryState) {
                        case GCDeviceBatteryStateFull:
                            batteryState = LI_BATTERY_STATE_FULL;
                            break;
                        case GCDeviceBatteryStateCharging:
                            batteryState = LI_BATTERY_STATE_CHARGING;
                            break;
                        case GCDeviceBatteryStateDischarging:
                            batteryState = LI_BATTERY_STATE_DISCHARGING;
                            break;
                        case GCDeviceBatteryStateUnknown:
                        default:
                            batteryState = LI_BATTERY_STATE_UNKNOWN;
                            break;
                    }
                    
                    LiSendControllerBatteryEvent(controller.playerIndex, batteryState, (uint8_t)(controller.gamepad.battery.batteryLevel * 100));
                    
                    controller.lastBatteryState = controller.gamepad.battery.batteryState;
                    controller.lastBatteryLevel = controller.gamepad.battery.batteryLevel;
                }
            }];
            
            // Fire the timer immediately to send the initial battery state
            [controller.batteryTimer fire];
        }
    }
}

-(void) cleanupControllerBattery:(Controller*) controller
{
    if (@available(iOS 14.0, tvOS 14.0, *)) {
        [controller.batteryTimer invalidate];
    }
}

-(BOOL) reportControllerArrival:(Controller*) limeController
{
    // Only report arrival once
    if (limeController.reportedArrival) {
        return YES;
    }
    
    // Starlight: the on-screen controller is never announced while a physical controller is connected,
    // and player 1 waits while it changes hands
    BOOL isOsc = limeController == _oscController;
    if (isOsc && [self physicalGamepadConnected]) {
        return NO;
    }
    if (_handoverPending && (isOsc || limeController.playerIndex == 0)) {
        return NO;
    }
    
    uint8_t type = LI_CTYPE_UNKNOWN;
    uint16_t capabilities = 0;
    uint32_t supportedButtonFlags = 0;
    
    GCController *controller = limeController.gamepad;
    if (controller) {
        // This is a physical controller with a corresponding GCController object
        
        // Start is always present
        supportedButtonFlags |= PLAY_FLAG;
        
        // Detect buttons present in the GCExtendedGamepad profile
        if (controller.extendedGamepad.dpad) {
            supportedButtonFlags |= UP_FLAG | DOWN_FLAG | LEFT_FLAG | RIGHT_FLAG;
        }
        if (controller.extendedGamepad.leftShoulder) {
            supportedButtonFlags |= LB_FLAG;
        }
        if (controller.extendedGamepad.rightShoulder) {
            supportedButtonFlags |= RB_FLAG;
        }
        if (@available(iOS 13.0, tvOS 13.0, *)) {
            if (controller.extendedGamepad.buttonOptions) {
                supportedButtonFlags |= BACK_FLAG;
            }
        }
        if (@available(iOS 14.0, tvOS 14.0, *)) {
            if (controller.extendedGamepad.buttonHome) {
                supportedButtonFlags |= SPECIAL_FLAG;
            }
        }
        if (controller.extendedGamepad.buttonA) {
            supportedButtonFlags |= A_FLAG;
        }
        if (controller.extendedGamepad.buttonB) {
            supportedButtonFlags |= B_FLAG;
        }
        if (controller.extendedGamepad.buttonX) {
            supportedButtonFlags |= X_FLAG;
        }
        if (controller.extendedGamepad.buttonY) {
            supportedButtonFlags |= Y_FLAG;
        }
        if (@available(iOS 12.1, tvOS 12.1, *)) {
            if (controller.extendedGamepad.leftThumbstickButton) {
                supportedButtonFlags |= LS_CLK_FLAG;
            }
            if (controller.extendedGamepad.rightThumbstickButton) {
                supportedButtonFlags |= RS_CLK_FLAG;
            }
        }
        
        if (@available(iOS 14.0, tvOS 14.0, *)) {
            // Xbox One/Series controller
            if (controller.physicalInputProfile.buttons[GCInputXboxPaddleOne]) {
                supportedButtonFlags |= PADDLE1_FLAG;
            }
            if (controller.physicalInputProfile.buttons[GCInputXboxPaddleTwo]) {
                supportedButtonFlags |= PADDLE2_FLAG;
            }
            if (controller.physicalInputProfile.buttons[GCInputXboxPaddleThree]) {
                supportedButtonFlags |= PADDLE3_FLAG;
            }
            if (controller.physicalInputProfile.buttons[GCInputXboxPaddleFour]) {
                supportedButtonFlags |= PADDLE4_FLAG;
            }
            if (@available(iOS 15.0, tvOS 15.0, *)) {
                if (controller.physicalInputProfile.buttons[GCInputButtonShare]) {
                    supportedButtonFlags |= MISC_FLAG;
                }
            }
            
            // DualShock/DualSense controller
            if (controller.physicalInputProfile.buttons[GCInputDualShockTouchpadButton]) {
                supportedButtonFlags |= TOUCHPAD_FLAG;
            }
            if (controller.physicalInputProfile.dpads[GCInputDualShockTouchpadOne]) {
                capabilities |= LI_CCAP_TOUCHPAD;
            }
            
            if ([controller.extendedGamepad isKindOfClass:[GCXboxGamepad class]]) {
                type = LI_CTYPE_XBOX;
            }
            else if ([controller.extendedGamepad isKindOfClass:[GCDualShockGamepad class]]) {
                type = LI_CTYPE_PS;
            }
            
            if (@available(iOS 14.5, tvOS 14.5, *)) {
                if ([controller.extendedGamepad isKindOfClass:[GCDualSenseGamepad class]]) {
                    type = LI_CTYPE_PS;
                }
            }
            
            // Starlight: Nintendo controllers (Switch Pro, Joy-Con) are announced as such
            if (type == LI_CTYPE_UNKNOWN) {
                NSString* kind = [ControllerSupport kindForController:controller];
                if ([kind isEqualToString:@"switch"]) {
                    type = LI_CTYPE_NINTENDO;
                }
                else if ([kind isEqualToString:@"dualsense"] || [kind isEqualToString:@"dualshock"]) {
                    type = LI_CTYPE_PS;
                }
                else if ([kind isEqualToString:@"xbox"]) {
                    type = LI_CTYPE_XBOX;
                }
            }
            
            // Detect supported haptics localities
            if (controller.haptics) {
                if ([controller.haptics.supportedLocalities containsObject:GCHapticsLocalityHandles]) {
                    capabilities |= LI_CCAP_RUMBLE;
                }
                if ([controller.haptics.supportedLocalities containsObject:GCHapticsLocalityTriggers]) {
                    capabilities |= LI_CCAP_TRIGGER_RUMBLE;
                }
            }
            
            // Detect supported motion sensors
            if (controller.motion) {
                if (controller.motion.hasGravityAndUserAcceleration) {
                    capabilities |= LI_CCAP_ACCEL;
                }
                if (controller.motion.hasRotationRate) {
                    capabilities |= LI_CCAP_GYRO;
                }
            }
            
            // Detect RGB LED support
            if (controller.light) {
                capabilities |= LI_CCAP_RGB_LED;
            }
            
            // Detect battery support
            if (controller.battery) {
                capabilities |= LI_CCAP_BATTERY_STATE;
            }
        }
        else {
            // This is a virtual controller corresponding to our OSC

            // Starlight: announced as the controller it's drawn as
            capabilities = 0;
            supportedButtonFlags =
                PLAY_FLAG | BACK_FLAG | UP_FLAG | DOWN_FLAG | LEFT_FLAG | RIGHT_FLAG |
                LB_FLAG | RB_FLAG | LS_CLK_FLAG | RS_CLK_FLAG | A_FLAG | B_FLAG | X_FLAG | Y_FLAG;
            switch (_oscStyle) {
                case OnScreenControlsLevelDualSense:
                    type = LI_CTYPE_PS;
                    supportedButtonFlags |= TOUCHPAD_FLAG;
                    break;
                case OnScreenControlsLevelSwitch:
                    type = LI_CTYPE_NINTENDO;
                    supportedButtonFlags |= MISC_FLAG;
                    break;
                default:
                    type = LI_CTYPE_XBOX;
                    break;
            }
        }
    }

    // Report the new controller to the host
    // NB: This will fail if the connection hasn't been fully established yet
    // and we will try again later.
    if (LiSendControllerArrivalEvent(controller.playerIndex,
                                     [self getActiveGamepadMask],
                                     type,
                                     supportedButtonFlags,
                                     capabilities) != 0) {
        return NO;
    }
    
    Log(LOG_I, @"Gamepad announced to the PC: player %d, %@, type %d, buttons %08x, capabilities %04x",
        (int)controller.playerIndex + 1, isOsc ? @"on-screen controller" : (controller.vendorName ?: @"controller"),
        type, supportedButtonFlags, capabilities);
    
    // Begin polling for battery status
    [self initializeControllerBattery:limeController];
    
    // Remember that we've reported arrival already
    limeController.reportedArrival = YES;
    return YES;
}

-(void) handleControllerTouchpad:(Controller*)controller touch:(GCControllerDirectionPad*)touch index:(int)index
{
    controller_touch_context_t context = index == 0 ? controller.primaryTouch : controller.secondaryTouch;
    
    // This magic is courtesy of SDL
    float normalizedX = (1.0f + touch.xAxis.value) * 0.5f;
    float normalizedY = 1.0f - (1.0f + touch.yAxis.value) * 0.5f;
    
    // If we went from a touch to no touch, generate a touch up event
    if ((context.lastX || context.lastY) && (!touch.xAxis.value && !touch.yAxis.value)) {
        LiSendControllerTouchEvent(controller.playerIndex, LI_TOUCH_EVENT_UP, index, normalizedX, normalizedY, 1.0f);
    }
    else if (touch.xAxis.value || touch.yAxis.value) {
        // If we went from no touch to a touch, generate a touch down event
        if (!context.lastX && !context.lastY) {
            LiSendControllerTouchEvent(controller.playerIndex, LI_TOUCH_EVENT_DOWN, index, normalizedX, normalizedY, 1.0f);
        }
        else if (context.lastX != touch.xAxis.value || context.lastY != touch.yAxis.value) {
            // Otherwise it's just a move
            LiSendControllerTouchEvent(controller.playerIndex, LI_TOUCH_EVENT_MOVE, index, normalizedX, normalizedY, 1.0f);
        }
    }
    
    // We have to assign the whole struct because this is a property rather than a standard
    // field that we could modify through a pointer.
    if (index == 0) {
        controller.primaryTouch = (controller_touch_context_t) {
            touch.xAxis.value,
            touch.yAxis.value
        };
    }
    else {
        controller.secondaryTouch = (controller_touch_context_t) {
            touch.xAxis.value,
            touch.yAxis.value
        };
    }
}

-(void) registerControllerCallbacks:(GCController*) controller
{
    if (controller != NULL) {
        // iOS 13 allows the Start button to behave like a normal button, however
        // older MFi controllers can send an instant down+up event for the start button
        // which means the button will not be down long enough to register on the PC.
        // To work around this issue, use the old controllerPausedHandler if the controller
        // doesn't have a Select button (which indicates it probably doesn't have a proper
        // Start button either).
        BOOL useLegacyPausedHandler = YES;
        if (@available(iOS 13.0, tvOS 13.0, *)) {
            if (controller.extendedGamepad != nil &&
                controller.extendedGamepad.buttonOptions != nil) {
                useLegacyPausedHandler = NO;
            }
        }
        
        if (useLegacyPausedHandler) {
            controller.controllerPausedHandler = ^(GCController *controller) {
                Controller* limeController = [self->_controllers objectForKey:[NSNumber numberWithInteger:controller.playerIndex]];
                
                // Get off the main thread
                dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
                    [self setButtonFlag:limeController flags:PLAY_FLAG];
                    [self updateFinished:limeController];
                    
                    // Pause for 100 ms
                    usleep(100 * 1000);
                    
                    [self clearButtonFlag:limeController flags:PLAY_FLAG];
                    [self updateFinished:limeController];
                });
            };
        }
        
        if (controller.extendedGamepad != NULL) {
            // Disable system gestures on the gamepad to avoid interfering
            // with in-game controller actions
            if (@available(iOS 14.0, tvOS 14.0, *)) {
                for (GCControllerElement* element in controller.physicalInputProfile.allElements) {
                    element.preferredSystemGestureState = GCSystemGestureStateDisabled;
                }
            }
            
            controller.extendedGamepad.valueChangedHandler = ^(GCExtendedGamepad *gamepad, GCControllerElement *element) {
                Controller* limeController = [self->_controllers objectForKey:[NSNumber numberWithInteger:gamepad.controller.playerIndex]];
                short leftStickX, leftStickY;
                short rightStickX, rightStickY;
                unsigned char leftTrigger, rightTrigger;
                
                if (self->_swapABXYButtons) {
                    UPDATE_BUTTON_FLAG(limeController, B_FLAG, gamepad.buttonA.pressed);
                    UPDATE_BUTTON_FLAG(limeController, A_FLAG, gamepad.buttonB.pressed);
                    UPDATE_BUTTON_FLAG(limeController, Y_FLAG, gamepad.buttonX.pressed);
                    UPDATE_BUTTON_FLAG(limeController, X_FLAG, gamepad.buttonY.pressed);
                }
                else {
                    UPDATE_BUTTON_FLAG(limeController, A_FLAG, gamepad.buttonA.pressed);
                    UPDATE_BUTTON_FLAG(limeController, B_FLAG, gamepad.buttonB.pressed);
                    UPDATE_BUTTON_FLAG(limeController, X_FLAG, gamepad.buttonX.pressed);
                    UPDATE_BUTTON_FLAG(limeController, Y_FLAG, gamepad.buttonY.pressed);
                }
                
                UPDATE_BUTTON_FLAG(limeController, UP_FLAG, gamepad.dpad.up.pressed);
                UPDATE_BUTTON_FLAG(limeController, DOWN_FLAG, gamepad.dpad.down.pressed);
                UPDATE_BUTTON_FLAG(limeController, LEFT_FLAG, gamepad.dpad.left.pressed);
                UPDATE_BUTTON_FLAG(limeController, RIGHT_FLAG, gamepad.dpad.right.pressed);
                
                UPDATE_BUTTON_FLAG(limeController, LB_FLAG, gamepad.leftShoulder.pressed);
                UPDATE_BUTTON_FLAG(limeController, RB_FLAG, gamepad.rightShoulder.pressed);
                
                // Yay, iOS 12.1 now supports analog stick buttons
                if (@available(iOS 12.1, tvOS 12.1, *)) {
                    if (gamepad.leftThumbstickButton != nil) {
                        UPDATE_BUTTON_FLAG(limeController, LS_CLK_FLAG, gamepad.leftThumbstickButton.pressed);
                    }
                    if (gamepad.rightThumbstickButton != nil) {
                        UPDATE_BUTTON_FLAG(limeController, RS_CLK_FLAG, gamepad.rightThumbstickButton.pressed);
                    }
                }
                
                if (@available(iOS 13.0, tvOS 13.0, *)) {
                    // Options button is optional (only present on Xbox One S and PS4 gamepads)
                    if (gamepad.buttonOptions != nil) {
                        UPDATE_BUTTON_FLAG(limeController, BACK_FLAG, gamepad.buttonOptions.pressed);

                        // For older MFi gamepads, the menu button will already be handled by
                        // the controllerPausedHandler.
                        UPDATE_BUTTON_FLAG(limeController, PLAY_FLAG, gamepad.buttonMenu.pressed);
                    }
                }
                
                if (@available(iOS 14.0, tvOS 14.0, *)) {
                    // Home/Guide button is optional (only present on Xbox One S and PS4 gamepads)
                    if (gamepad.buttonHome != nil) {
                        UPDATE_BUTTON_FLAG(limeController, SPECIAL_FLAG, gamepad.buttonHome.pressed);
                    }
                    
                    // Xbox One/Series controllers
                    if (gamepad.controller.physicalInputProfile.buttons[GCInputXboxPaddleOne]) {
                        UPDATE_BUTTON_FLAG(limeController, PADDLE1_FLAG, gamepad.controller.physicalInputProfile.buttons[GCInputXboxPaddleOne].pressed);
                    }
                    if (gamepad.controller.physicalInputProfile.buttons[GCInputXboxPaddleTwo]) {
                        UPDATE_BUTTON_FLAG(limeController, PADDLE2_FLAG, gamepad.controller.physicalInputProfile.buttons[GCInputXboxPaddleTwo].pressed);
                    }
                    if (gamepad.controller.physicalInputProfile.buttons[GCInputXboxPaddleThree]) {
                        UPDATE_BUTTON_FLAG(limeController, PADDLE3_FLAG, gamepad.controller.physicalInputProfile.buttons[GCInputXboxPaddleThree].pressed);
                    }
                    if (gamepad.controller.physicalInputProfile.buttons[GCInputXboxPaddleFour]) {
                        UPDATE_BUTTON_FLAG(limeController, PADDLE4_FLAG, gamepad.controller.physicalInputProfile.buttons[GCInputXboxPaddleFour].pressed);
                    }
                    if (@available(iOS 15.0, tvOS 15.0, *)) {
                        if (gamepad.controller.physicalInputProfile.buttons[GCInputButtonShare]) {
                            UPDATE_BUTTON_FLAG(limeController, MISC_FLAG, gamepad.controller.physicalInputProfile.buttons[GCInputButtonShare].pressed);
                        }
                    }
                    
                    // DualShock/DualSense controllers
                    if (gamepad.controller.physicalInputProfile.buttons[GCInputDualShockTouchpadButton]) {
                        UPDATE_BUTTON_FLAG(limeController, TOUCHPAD_FLAG, gamepad.controller.physicalInputProfile.buttons[GCInputDualShockTouchpadButton].pressed);
                    }
                    if (gamepad.controller.physicalInputProfile.dpads[GCInputDualShockTouchpadOne]) {
                        [self handleControllerTouchpad:limeController
                                                 touch:gamepad.controller.physicalInputProfile.dpads[GCInputDualShockTouchpadOne]
                                                 index:0];
                    }
                    if (gamepad.controller.physicalInputProfile.dpads[GCInputDualShockTouchpadTwo]) {
                        [self handleControllerTouchpad:limeController
                                                 touch:gamepad.controller.physicalInputProfile.dpads[GCInputDualShockTouchpadTwo]
                                                 index:1];
                    }
                }
                
                leftStickX = gamepad.leftThumbstick.xAxis.value * 0x7FFE;
                leftStickY = gamepad.leftThumbstick.yAxis.value * 0x7FFE;
                
                rightStickX = gamepad.rightThumbstick.xAxis.value * 0x7FFE;
                rightStickY = gamepad.rightThumbstick.yAxis.value * 0x7FFE;
                
                leftTrigger = gamepad.leftTrigger.value * 0xFF;
                rightTrigger = gamepad.rightTrigger.value * 0xFF;
                
                [self updateLeftStick:limeController x:leftStickX y:leftStickY];
                [self updateRightStick:limeController x:rightStickX y:rightStickY];
                [self updateTriggers:limeController left:leftTrigger right:rightTrigger];
                [self updateFinished:limeController];
            };
        }
    } else {
        Log(LOG_W, @"Tried to register controller callbacks on NULL controller");
    }
}

-(void) unregisterMouseCallbacks:(GCMouse*)mouse API_AVAILABLE(ios(14.0)) {
    mouse.mouseInput.mouseMovedHandler = nil;
    
    mouse.mouseInput.leftButton.pressedChangedHandler = nil;
    mouse.mouseInput.middleButton.pressedChangedHandler = nil;
    mouse.mouseInput.rightButton.pressedChangedHandler = nil;
    
    for (GCControllerButtonInput* auxButton in mouse.mouseInput.auxiliaryButtons) {
        auxButton.pressedChangedHandler = nil;
    }
    
#if TARGET_OS_TV
    mouse.mouseInput.scroll.xAxis.valueChangedHandler = nil;
    mouse.mouseInput.scroll.yAxis.valueChangedHandler = nil;
#endif
}

-(void) registerMouseCallbacks:(GCMouse*) mouse API_AVAILABLE(ios(14.0)) {
    mouse.mouseInput.mouseMovedHandler = ^(GCMouseInput * _Nonnull mouse, float deltaX, float deltaY) {
        self->accumulatedDeltaX += deltaX / MOUSE_SPEED_DIVISOR;
        self->accumulatedDeltaY += -deltaY / MOUSE_SPEED_DIVISOR;
        
        short truncatedDeltaX = (short)self->accumulatedDeltaX;
        short truncatedDeltaY = (short)self->accumulatedDeltaY;
        
        if (truncatedDeltaX != 0 || truncatedDeltaY != 0) {
            LiSendMouseMoveEvent(truncatedDeltaX, truncatedDeltaY);
            
            self->accumulatedDeltaX -= truncatedDeltaX;
            self->accumulatedDeltaY -= truncatedDeltaY;
        }
    };
    
    mouse.mouseInput.leftButton.pressedChangedHandler = ^(GCControllerButtonInput * _Nonnull button, float value, BOOL pressed) {
        LiSendMouseButtonEvent(pressed ? BUTTON_ACTION_PRESS : BUTTON_ACTION_RELEASE, BUTTON_LEFT);
    };
    mouse.mouseInput.middleButton.pressedChangedHandler = ^(GCControllerButtonInput * _Nonnull button, float value, BOOL pressed) {
        LiSendMouseButtonEvent(pressed ? BUTTON_ACTION_PRESS : BUTTON_ACTION_RELEASE, BUTTON_MIDDLE);
    };
    mouse.mouseInput.rightButton.pressedChangedHandler = ^(GCControllerButtonInput * _Nonnull button, float value, BOOL pressed) {
        LiSendMouseButtonEvent(pressed ? BUTTON_ACTION_PRESS : BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
    };
    
    if (mouse.mouseInput.auxiliaryButtons != nil) {
        if (mouse.mouseInput.auxiliaryButtons.count >= 1) {
            mouse.mouseInput.auxiliaryButtons[0].pressedChangedHandler = ^(GCControllerButtonInput * _Nonnull button, float value, BOOL pressed) {
                LiSendMouseButtonEvent(pressed ? BUTTON_ACTION_PRESS : BUTTON_ACTION_RELEASE, BUTTON_X1);
            };
        }
        if (mouse.mouseInput.auxiliaryButtons.count >= 2) {
            mouse.mouseInput.auxiliaryButtons[1].pressedChangedHandler = ^(GCControllerButtonInput * _Nonnull button, float value, BOOL pressed) {
                LiSendMouseButtonEvent(pressed ? BUTTON_ACTION_PRESS : BUTTON_ACTION_RELEASE, BUTTON_X2);
            };
        }
    }
    
    // We use UIPanGestureRecognizer on iPadOS because it allows us to distinguish
    // between discrete and continuous scroll events and also works around a bug
    // in iPadOS 15 where discrete scroll events are dropped. tvOS only supports
    // GCMouse for mice, so we will have to just use it and hope for the best.
#if TARGET_OS_TV
    mouse.mouseInput.scroll.xAxis.valueChangedHandler = ^(GCControllerAxisInput * _Nonnull axis, float value) {
        self->accumulatedScrollX += value;
        
        short truncatedScrollX = (short)self->accumulatedScrollX;
        
        if (truncatedScrollX != 0) {
            // Direction is reversed from vertical scrolling
            LiSendHighResHScrollEvent(-truncatedScrollX * 20);
            
            self->accumulatedScrollX -= truncatedScrollX;
        }
    };
    mouse.mouseInput.scroll.yAxis.valueChangedHandler = ^(GCControllerAxisInput * _Nonnull axis, float value) {
        self->accumulatedScrollY += value;
        
        short truncatedScrollY = (short)self->accumulatedScrollY;
        
        if (truncatedScrollY != 0) {
            LiSendHighResScrollEvent(truncatedScrollY * 20);
            
            self->accumulatedScrollY -= truncatedScrollY;
        }
    };
#endif
}

// Starlight: the on-screen controller shows in the style chosen in Settings, and hides while a physical
// controller is connected. When that controller is disconnected it comes back in that controller's style.
-(BOOL) physicalGamepadConnected
{
    for (GCController* controller in [GCController controllers]) {
        if ([ControllerSupport isSupportedGamepad:controller]) {
            return YES;
        }
    }
    return NO;
}

-(void) updateAutoOnScreenControlMode
{
    if (_osc == NULL) {
        return;
    }
    
    if (_oscChoice == OnScreenControlsLevelOff || [self physicalGamepadConnected]) {
        [_osc setLevel:OnScreenControlsLevelOff];
    }
    else if ([ControllerSupport hasKeyboardOrMouse]) {
        // Keyboard or mouse connected: out of the way, and the virtual controller leaves the PC so it
        // doesn't confuse games (it comes back with the first touch once they're disconnected)
        [_osc setLevel:OnScreenControlsLevelOff];
        if (_oscController.reportedArrival && [_controllers objectForKey:@0] == nil) {
            _oscController.reportedArrival = NO;
            LiSendMultiControllerEvent(0, [self getActiveGamepadMask] & ~1, 0, 0, 0, 0, 0, 0, 0);
        }
    }
    else {
        [_osc setLevel:_oscStyle];
    }
}

// The PC should see the on-screen controller as the new style: take the old one away, and announce
// the new one with its next input
-(void) resetOscArrival
{
    if (!_oscController.reportedArrival) {
        return;
    }
    _oscController.reportedArrival = NO;
    if ([_controllers objectForKey:@0] == nil) {
        uint16_t mask = [self getActiveGamepadMask] & ~1;
        LiSendMultiControllerEvent(0, mask, 0, 0, 0, 0, 0, 0, 0);
    }
}

-(void) setOscStyle:(NSInteger)style
{
    if (style == OnScreenControlsLevelOff || style == _oscStyle) {
        return;
    }
    _oscStyle = style;
    [self resetOscArrival];
}

+(NSInteger) oscStyleForKind:(NSString*)kind
{
    if ([kind isEqualToString:@"dualsense"] || [kind isEqualToString:@"dualshock"]) {
        return OnScreenControlsLevelDualSense;
    }
    if ([kind isEqualToString:@"switch"]) {
        return OnScreenControlsLevelSwitch;
    }
    if ([kind isEqualToString:@"xbox"]) {
        return OnScreenControlsLevelXbox;
    }
    return OnScreenControlsLevelOff;
}

// Player 1 changes hands (on-screen controller <-> physical controller): unplug it on the PC, wait a moment so
// the PC lets go of it, then announce the new one (with its real type) and let its input through
-(void) handOverPlayerOne:(NSString*)reason then:(dispatch_block_t)then
{
    Log(LOG_I, @"Gamepad handover (%@): unplugging player 1 on the PC", reason);
    _oscController.reportedArrival = NO;
    Controller* physical = [_controllers objectForKey:@0];
    physical.reportedArrival = NO;
    LiSendMultiControllerEvent(0, [self getActiveGamepadMask] & ~1, 0, 0, 0, 0, 0, 0, 0);
    
    _handoverPending = YES;
    NSUInteger generation = ++_handoverGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation != self->_handoverGeneration) {
            return;
        }
        self->_handoverPending = NO;
        Log(LOG_I, @"Gamepad handover (%@): player 1 can be announced again", reason);
        if (then != nil) {
            then();
        }
    });
}

-(void) configureOnScreenControls:(OnScreenControls*)osc choice:(NSInteger)choice
{
    if (choice < OnScreenControlsLevelOff || choice > OnScreenControlsLevelSwitch) {
        choice = OnScreenControlsLevelXbox;
    }
    BOOL choiceChanged = choice != _oscChoice;
    _osc = osc;
    _oscChoice = osc != nil ? choice : OnScreenControlsLevelOff;
    _oscEnabled = _oscChoice != OnScreenControlsLevelOff;
    if (choiceChanged && _oscChoice != OnScreenControlsLevelOff) {
        [self setOscStyle:_oscChoice];
    }
    [self updateAutoOnScreenControlMode];
}

-(void) oscMenuTapped
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([self->_delegate respondsToSelector:@selector(streamMenuRequested)]) {
            [self->_delegate streamMenuRequested];
        }
    });
}

-(Controller*) assignController:(GCController*)controller {
    for (int i = 0; i < 4; i++) {
        if (!(_controllerNumbers & (1 << i))) {
            _controllerNumbers |= (1 << i);
            controller.playerIndex = i;
            
            Controller* limeController = [[Controller alloc] init];
            limeController.playerIndex = i;
            limeController.supportedEmulationFlags = EMULATING_SPECIAL | EMULATING_SELECT;
            if ([_delegate respondsToSelector:@selector(streamMenuRequested)]) {
                // Starlight handles Start itself (hold = stream menu) and Start+Select (tap = Guide)
                limeController.supportedEmulationFlags &= ~EMULATING_SPECIAL;
            }
            limeController.gamepad = controller;

            // If this is player 0, it shares state with the OSC
            if (i == 0) {
                limeController.mergedWithController = _oscController;
                _oscController.mergedWithController = limeController;
            }
            
            if (@available(iOS 13.0, tvOS 13.0, *)) {
                if (controller.extendedGamepad != nil &&
                    controller.extendedGamepad.buttonOptions != nil) {
                    // Disable select button emulation since we have a physical select button
                    limeController.supportedEmulationFlags &= ~EMULATING_SELECT;
                }
            }
            
            if (@available(iOS 14.0, tvOS 14.0, *)) {
                if (controller.extendedGamepad != nil &&
                    controller.extendedGamepad.buttonHome != nil) {
                    // Disable special button emulation since we have a physical special button
                    limeController.supportedEmulationFlags &= ~EMULATING_SPECIAL;
                }
            }
            
            // Prepare controller haptics for use
            [self initializeControllerHaptics:limeController];

            [_controllers setObject:limeController forKey:[NSNumber numberWithInteger:controller.playerIndex]];
            
            Log(LOG_I, @"Assigning controller index: %d", i);
            return limeController;
        }
    }
    
    return nil;
}

-(Controller*) getOscController {
    return _oscController;
}

+(bool) isSupportedGamepad:(GCController*) controller {
    return controller.extendedGamepad != nil;
}

#pragma clang diagnostic pop

+(int) getGamepadCount {
    int count = 0;
    
    for (GCController* controller in [GCController controllers]) {
        if ([ControllerSupport isSupportedGamepad:controller]) {
            count++;
        }
    }
    
    return count;
}

+(int) getConnectedGamepadMask:(StreamConfiguration*)streamConfig {
    int mask = 0;
    
    if (streamConfig.multiController) {
        int i = 0;
        for (GCController* controller in [GCController controllers]) {
            if ([ControllerSupport isSupportedGamepad:controller]) {
                mask |= 1 << i++;
            }
        }
    }
    else {
        // Some games don't deal with having controller reconnected
        // properly so always report controller 1 if not in MC mode
        mask = 0x1;
    }
    
    DataManager* dataMan = [[DataManager alloc] init];
    TemporarySettings* settings = [dataMan getSettings];
    OnScreenControlsLevel level = (OnScreenControlsLevel)[settings.onscreenControls integerValue];
    
    // Even if no gamepads are present, we will always count one if the on-screen controller is on.
    // Touchscreen mode turns it off.
    if (level != OnScreenControlsLevelOff && !settings.absoluteTouchMode) {
        mask |= 0x1;
    }
    
    return mask;
}

-(NSUInteger) getConnectedGamepadCount
{
    return _controllers.count;
}

-(id) initWithConfig:(StreamConfiguration*)streamConfig delegate:(id<ControllerSupportDelegate>)delegate
{
    self = [super init];
    
    _controllerStreamLock = [[NSLock alloc] init];
    _controllers = [[NSMutableDictionary alloc] init];
    _controllerNumbers = 0;
    _multiController = streamConfig.multiController;
    _swapABXYButtons = streamConfig.swapABXYButtons;
    _delegate = delegate;

    _oscController = [[Controller alloc] init];
    _oscController.playerIndex = 0;

    DataManager* dataMan = [[DataManager alloc] init];
    TemporarySettings* oscSettings = [dataMan getSettings];
    _oscChoice = [oscSettings.onscreenControls integerValue];
    if (_oscChoice < OnScreenControlsLevelOff || _oscChoice > OnScreenControlsLevelSwitch || oscSettings.absoluteTouchMode) {
        _oscChoice = OnScreenControlsLevelOff;
    }
    _oscStyle = _oscChoice != OnScreenControlsLevelOff ? _oscChoice : OnScreenControlsLevelXbox;
    _oscEnabled = _oscChoice != OnScreenControlsLevelOff;
    _hostUUID = streamConfig.hostUUID;
    
    Log(LOG_I, @"Number of supported controllers connected: %d", [ControllerSupport getGamepadCount]);
    Log(LOG_I, @"Multi-controller: %d", _multiController);
    
    for (GCController* controller in [GCController controllers]) {
        if ([ControllerSupport isSupportedGamepad:controller]) {
            [self assignController:controller];
            [self registerControllerCallbacks:controller];
            
            // Note: We cannot report controller arrival to the host here,
            // because the connection has not been established yet.
        }
    }
    
    if (@available(iOS 14.0, tvOS 14.0, *)) {
        for (GCMouse* mouse in [GCMouse mice]) {
            [self registerMouseCallbacks:mouse];
        }
    }
    
    _controllerConnectObserver = [[NSNotificationCenter defaultCenter] addObserverForName:GCControllerDidConnectNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
        Log(LOG_I, @"Controller connected!");
        
        GCController* controller = note.object;
        
        if (![ControllerSupport isSupportedGamepad:controller]) {
            // Ignore micro gamepads and motion controllers
            return;
        }
        
        Controller* limeController = [self assignController:controller];
        if (limeController) {
            // Register callbacks on the new controller
            [self registerControllerCallbacks:controller];
            
            // Re-evaluate the on-screen control mode (it hides now, without sending anything more)
            [self updateAutoOnScreenControlMode];
            
            if (limeController.playerIndex == 0 && self->_oscEnabled) {
                // Starlight: player 1 may be the on-screen controller on the PC: unplug it, then announce
                // this one as what it is
                __weak Controller* weakController = limeController;
                [self handOverPlayerOne:@"controller connected" then:^{
                    Controller* strongController = weakController;
                    if (strongController != nil && [self->_controllers objectForKey:@0] == strongController) {
                        [self reportControllerArrival:strongController];
                        [self updateFinished:strongController];
                    }
                }];
            }
            else {
                // Report the controller arrival to the host if we're connected
                [self reportControllerArrival:limeController];
            }
            
            // Notify the delegate
            [self->_delegate gamepadPresenceChanged];
        }
    }];
    _controllerDisconnectObserver = [[NSNotificationCenter defaultCenter] addObserverForName:GCControllerDidDisconnectNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
        Log(LOG_I, @"Controller disconnected!");
        
        GCController* controller = note.object;
        
        if (![ControllerSupport isSupportedGamepad:controller]) {
            // Ignore micro gamepads and motion controllers
            return;
        }
        
        [self unregisterControllerCallbacks:controller];
        self->_controllerNumbers &= ~(1 << controller.playerIndex);
        Log(LOG_I, @"Unassigning controller index: %ld", (long)controller.playerIndex);
        
        Controller* limeController = [self->_controllers objectForKey:[NSNumber numberWithInteger:controller.playerIndex]];
        if (limeController) {
            // Starlight: triggers back to normal
            [self resetAdaptiveTriggers:limeController];
            
            // Stop haptics on this controller
            [self cleanupControllerHaptics:limeController];
            
            // Stop motion reports on this controller
            [self cleanupControllerMotion:limeController];
            
            // Stop battery reports on this controller
            [self cleanupControllerBattery:limeController];
            
            // Disassociate this controller from any controllers merged with it
            if (limeController.mergedWithController) {
                assert(limeController.mergedWithController.mergedWithController == limeController);
                limeController.mergedWithController.mergedWithController = nil;
            }
            
            // Inform the server of the updated active gamepads before removing this controller
            [self updateFinished:limeController];
            [self->_controllers removeObjectForKey:[NSNumber numberWithInteger:controller.playerIndex]];
            if (self->_oscController.mergedWithController == limeController) {
                // Starlight: the on-screen controller no longer carries the old controller's last state
                self->_oscController.mergedWithController = nil;
            }
            
            // Starlight: the on-screen controller comes back looking like the controller that just left
            // (announced to the PC as such with its first input)
            if (self->_oscEnabled && ![self physicalGamepadConnected]) {
                NSInteger style = [ControllerSupport oscStyleForKind:[ControllerSupport kindForController:controller]];
                if (style != OnScreenControlsLevelOff) {
                    self->_oscStyle = style;
                }
                if (controller.playerIndex == 0 || !self->_multiController) {
                    // Unplug the controller that left; the on-screen controller is announced with its first input
                    [self handOverPlayerOne:@"controller disconnected" then:nil];
                }
            }
            
            // Re-evaluate the on-screen control mode
            [self updateAutoOnScreenControlMode];
            
            // Notify the delegate
            [self->_delegate gamepadPresenceChanged];
        }
    }];
    
    if (@available(iOS 14.0, tvOS 14.0, *)) {
        _mouseConnectObserver = [[NSNotificationCenter defaultCenter] addObserverForName:GCMouseDidConnectNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
            Log(LOG_I, @"Mouse connected!");
            
            GCMouse* mouse = note.object;
            
            // Register for mouse events
            [self registerMouseCallbacks: mouse];

            // Re-evaluate the on-screen control mode
            [self updateAutoOnScreenControlMode];
            
            // Notify the delegate
            [self->_delegate mousePresenceChanged];
        }];
        _mouseDisconnectObserver = [[NSNotificationCenter defaultCenter] addObserverForName:GCMouseDidDisconnectNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
            Log(LOG_I, @"Mouse disconnected!");
            
            GCMouse* mouse = note.object;
            
            // Unregister for mouse events
            [self unregisterMouseCallbacks: mouse];

            // Re-evaluate the on-screen control mode
            [self updateAutoOnScreenControlMode];
            
            // Notify the delegate
            [self->_delegate mousePresenceChanged];
        }];
        _keyboardConnectObserver = [[NSNotificationCenter defaultCenter] addObserverForName:GCKeyboardDidConnectNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
            Log(LOG_I, @"Keyboard connected!");
            
            // Re-evaluate the on-screen control mode
            [self updateAutoOnScreenControlMode];
        }];
        _keyboardDisconnectObserver = [[NSNotificationCenter defaultCenter] addObserverForName:GCKeyboardDidDisconnectNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
            Log(LOG_I, @"Keyboard disconnected!");

            // Re-evaluate the on-screen control mode
            [self updateAutoOnScreenControlMode];
        }];
    }
    
    return self;
}

// Starlight: changed from the stream menu's Stream Settings
-(void) setSwapABXYButtons:(BOOL)swap
{
    _swapABXYButtons = swap;
}

// Starlight: the stream reconnected with Multi-Controller Mode changed
-(void) setMultiController:(BOOL)multiController
{
    _multiController = multiController;
}

-(void) connectionEstablished
{
    // Starlight: remember whether this PC takes the controller's touchpad (for Settings)
    [ControllerSupport noteHostControllerFeature:@"touchpad"
                                       supported:(LiGetHostFeatureFlags() & LI_FF_CONTROLLER_TOUCH_EVENTS) != 0
                                            host:_hostUUID];

    for (Controller* controller in [_controllers allValues]) {
        // Report the controller arrival to the host if we haven't done so yet
        [self reportControllerArrival:controller];
    }
}

-(void) cleanup
{
    [[NSNotificationCenter defaultCenter] removeObserver:_controllerConnectObserver];
    [[NSNotificationCenter defaultCenter] removeObserver:_controllerDisconnectObserver];
    [[NSNotificationCenter defaultCenter] removeObserver:_mouseConnectObserver];
    [[NSNotificationCenter defaultCenter] removeObserver:_mouseDisconnectObserver];
    [[NSNotificationCenter defaultCenter] removeObserver:_keyboardConnectObserver];
    [[NSNotificationCenter defaultCenter] removeObserver:_keyboardDisconnectObserver];
    
    _controllerConnectObserver = nil;
    _controllerDisconnectObserver = nil;
    _mouseConnectObserver = nil;
    _mouseDisconnectObserver = nil;
    _keyboardConnectObserver = nil;
    _keyboardDisconnectObserver = nil;
    
    _controllerNumbers = 0;
    
    for (Controller* controller in [_controllers allValues]) {
        [self resetAdaptiveTriggers:controller];
        [self cleanupControllerHaptics:controller];
        [self cleanupControllerMotion:controller];
        [self cleanupControllerBattery:controller];
    }
    [_controllers removeAllObjects];
    
    for (GCController* controller in [GCController controllers]) {
        if ([ControllerSupport isSupportedGamepad:controller]) {
            [self unregisterControllerCallbacks:controller];
        }
    }
    
    if (@available(iOS 14.0, tvOS 14.0, *)) {
        for (GCMouse* mouse in [GCMouse mice]) {
            [self unregisterMouseCallbacks:mouse];
        }
    }
}

@end
