//
//  StarlightDeviceBackup.m
//  Starlight
//
//  Reinstalling Starlight on the same device brings it back as it was, without the setup or a new PIN.
//
//  Deleting the app erases its files, settings and database, so Moonlight would make a new client identity and the
//  PC would see a new device. Starlight keeps a copy of this device's identity (client certificate and key) and of
//  the PCs it's paired with (with their certificates) in the Keychain, which iOS keeps when an app is deleted. The
//  copy is for this device only: it never syncs (each device is its own client on the PC, with its own access).
//  On a fresh install it's put back before Moonlight starts, where Moonlight already keeps these things, with
//  Moonlight's own DataManager, so no Moonlight code changes.
//
//  iOS keeping Keychain items after an app is deleted is today's behaviour, not a promise: without the copy, a
//  reinstall just asks for the setup and the PIN again. Reset Starlight erases the copy (it deletes every Keychain
//  item of this device).
//

#import <UIKit/UIKit.h>
#import <Security/Security.h>
#import "DataManager.h"
#import "TemporaryHost.h"

static NSString* const kService = @"Starlight.DeviceBackup";
static NSString* const kAccount = @"Identity";
static NSString* const kOnboardingDoneKey = @"StarlightOnboardingDone";

@interface StarlightDeviceBackup : NSObject
@end

@implementation StarlightDeviceBackup

+ (void)load {
    NSNotificationCenter* center = [NSNotificationCenter defaultCenter];
    // Right after application:didFinishLaunching:, before the scene and the Home load the PCs
    [center addObserver:self selector:@selector(restoreIfNeeded)
                   name:UIApplicationDidFinishLaunchingNotification object:nil];
    [center addObserver:self selector:@selector(save)
                   name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(save)
                   name:UIApplicationWillTerminateNotification object:nil];
}

+ (NSString*)documentsPath:(NSString*)file {
    NSString* documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [documents stringByAppendingPathComponent:file];
}

+ (NSArray<NSString*>*)identityFiles {
    return @[ @"client.crt", @"client.key", @"client.p12" ];
}

#pragma mark - Keychain (this device only, never synced)

+ (NSDictionary*)query {
    return @{ (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
              (__bridge id)kSecAttrService: kService,
              (__bridge id)kSecAttrAccount: kAccount,
              (__bridge id)kSecAttrSynchronizable: @NO };
}

+ (NSDictionary*)stored {
    NSMutableDictionary* query = [[self query] mutableCopy];
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &result) != errSecSuccess || result == NULL) {
        return nil;
    }
    NSData* data = (__bridge_transfer NSData*)result;
    id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:nil];
    return [plist isKindOfClass:[NSDictionary class]] ? plist : nil;
}

+ (void)store:(NSDictionary*)backup {
    NSData* data = [NSPropertyListSerialization dataWithPropertyList:backup format:NSPropertyListBinaryFormat_v1_0
                                                             options:0 error:nil];
    if (data == nil) {
        return;
    }
    SecItemDelete((__bridge CFDictionaryRef)[self query]);
    NSMutableDictionary* item = [[self query] mutableCopy];
    item[(__bridge id)kSecValueData] = data;
    item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    SecItemAdd((__bridge CFDictionaryRef)item, NULL);
}

#pragma mark - Save

// Keeps the copy up to date (when the app goes to the background): only once paired with a PC
+ (void)save {
    NSMutableDictionary* identity = [NSMutableDictionary dictionary];
    for (NSString* file in [self identityFiles]) {
        NSData* data = [NSData dataWithContentsOfFile:[self documentsPath:file]];
        if (data == nil) {
            return;
        }
        identity[file] = data;
    }

    DataManager* dataMan = [[DataManager alloc] init];
    NSMutableArray* hosts = [NSMutableArray array];
    for (TemporaryHost* host in [dataMan getHosts]) {
        if (host.pairState != PairStatePaired || host.serverCert == nil || host.uuid.length == 0) {
            continue;
        }
        NSMutableDictionary* entry = [NSMutableDictionary dictionary];
        entry[@"uuid"] = host.uuid;
        entry[@"name"] = host.name ?: @"";
        entry[@"serverCert"] = host.serverCert;
        entry[@"codecs"] = @(host.serverCodecModeSupport);
        if (host.address) entry[@"address"] = host.address;
        if (host.localAddress) entry[@"localAddress"] = host.localAddress;
        if (host.externalAddress) entry[@"externalAddress"] = host.externalAddress;
        if (host.ipv6Address) entry[@"ipv6Address"] = host.ipv6Address;
        if (host.mac) entry[@"mac"] = host.mac;
        [hosts addObject:entry];
    }
    if (hosts.count == 0) {
        return;
    }

    NSMutableDictionary* backup = [NSMutableDictionary dictionary];
    backup[@"version"] = @1;
    backup[@"identity"] = identity;
    backup[@"hosts"] = hosts;
    NSString* uniqueId = [dataMan getUniqueId];
    if (uniqueId) backup[@"uniqueId"] = uniqueId;
    if (![backup isEqualToDictionary:[self stored] ?: @{}]) {
        [self store:backup];
    }
}

#pragma mark - Restore

// A fresh install (no identity, no PCs) with a copy in the Keychain: put it back
+ (void)restoreIfNeeded {
    NSFileManager* fm = [NSFileManager defaultManager];
    for (NSString* file in [self identityFiles]) {
        if ([fm fileExistsAtPath:[self documentsPath:file]]) {
            return;
        }
    }
    DataManager* dataMan = [[DataManager alloc] init];
    if ([dataMan getHosts].count > 0) {
        return;
    }
    NSDictionary* backup = [self stored];
    NSDictionary* identity = backup[@"identity"];
    NSArray* hosts = backup[@"hosts"];
    if (![identity isKindOfClass:[NSDictionary class]] || ![hosts isKindOfClass:[NSArray class]] || hosts.count == 0) {
        return;
    }
    for (NSString* file in [self identityFiles]) {
        if (![identity[file] isKindOfClass:[NSData class]]) {
            return;
        }
    }

    for (NSString* file in [self identityFiles]) {
        [identity[file] writeToFile:[self documentsPath:file] atomically:YES];
    }
    if ([backup[@"uniqueId"] isKindOfClass:[NSString class]]) {
        [dataMan updateUniqueId:backup[@"uniqueId"]];
    }
    for (NSDictionary* entry in hosts) {
        if (![entry isKindOfClass:[NSDictionary class]] || ![entry[@"uuid"] isKindOfClass:[NSString class]]) {
            continue;
        }
        TemporaryHost* host = [[TemporaryHost alloc] init];
        host.uuid = entry[@"uuid"];
        host.name = entry[@"name"];
        host.serverCert = entry[@"serverCert"];
        host.serverCodecModeSupport = [entry[@"codecs"] intValue];
        host.address = entry[@"address"];
        host.localAddress = entry[@"localAddress"];
        host.externalAddress = entry[@"externalAddress"];
        host.ipv6Address = entry[@"ipv6Address"];
        host.mac = entry[@"mac"];
        host.pairState = PairStatePaired;
        [dataMan updateHost:host];
    }
    // Already set up on this device: no setup
    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kOnboardingDoneKey];
}

@end
