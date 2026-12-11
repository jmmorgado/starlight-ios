//
//  AppDelegate.m
//  Moonlight
//
//  Created by Diego Waxemberg on 1/17/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

#import "AppDelegate.h"
#import "Moonlight-Swift.h"

@implementation AppDelegate

@synthesize managedObjectContext = _managedObjectContext;
@synthesize managedObjectModel = _managedObjectModel;
@synthesize persistentStoreCoordinator = _persistentStoreCoordinator;

static NSOperationQueue* mainQueue;

#if TARGET_OS_TV
static NSString* DB_NAME = @"Moonlight_tvOS.bin";
#else
static NSString* DB_NAME = @"Limelight_iOS.sqlite";
#endif

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
#if !TARGET_OS_TV
    UIApplicationShortcutItem* shortcut = [launchOptions valueForKey:UIApplicationLaunchOptionsShortcutItemKey];
    if (shortcut != nil) {
        [self handleShortcutItem:shortcut];
    }
#endif
    
    // "Start Game" from the Shortcuts app / Siri / Spotlight (StarlightAppIntents.swift)
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleIntentLaunchRequest:)
                                                 name:@"StarlightLaunchRequest"
                                               object:nil];
    
    // Cold start from a starlight:// link: queue the launch before any UI loads,
    // so the main screen never shows
    NSURL* launchURL = [launchOptions valueForKey:UIApplicationLaunchOptionsURLKey];
    if (launchURL != nil) {
        [self queueLaunchFromURL:launchURL];
    }
    return YES;
}

#if !TARGET_OS_TV
// "PC" items open a PC's app list; "App" items (pinned games) launch straight into a stream
- (void)handleShortcutItem:(UIApplicationShortcutItem*)shortcutItem {
    if ([shortcutItem.type isEqualToString:@"App"]) {
        NSString* hostParam = [shortcutItem.userInfo objectForKey:@"host"];
        NSString* appParam = [shortcutItem.userInfo objectForKey:@"app"];
        if (hostParam != nil && appParam != nil) {
            _pendingLaunchHost = hostParam;
            _pendingLaunchApp = appParam;
            [[NSNotificationCenter defaultCenter] postNotificationName:@"StarlightPendingLaunch" object:nil];
        }
    }
    else {
        _pcUuidToLoad = (NSString*)[shortcutItem.userInfo objectForKey:@"UUID"];
    }
}
#endif

- (void)handleIntentLaunchRequest:(NSNotification*)notification {
    NSString* hostParam = notification.userInfo[@"host"];
    NSString* appParam = notification.userInfo[@"app"];
    if (hostParam.length == 0 || appParam.length == 0) {
        return;
    }
    Log(LOG_I, @"Received Shortcuts launch for host '%@', app '%@'", hostParam, appParam);
    _pendingLaunchHost = hostParam;
    _pendingLaunchApp = appParam;
    [[NSNotificationCenter defaultCenter] postNotificationName:@"StarlightPendingLaunch" object:nil];
}

- (BOOL)queueLaunchFromURL:(NSURL*)url {
    // Starlight: starlight://game?id=<game ID> opens the game's page (the Apple TV's Top Shelf), as Spotlight does
    if ([[url.scheme lowercaseString] isEqualToString:@"starlight"] && [[url.host lowercaseString] isEqualToString:@"game"]) {
        NSString* gameId = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems.firstObject.value;
        if (gameId.length == 0) {
            return NO;
        }
        [[NSUserDefaults standardUserDefaults] setObject:gameId forKey:@"StarlightPendingOpenGame"];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"StarlightOpenGame" object:nil];
        return YES;
    }
    if (![[url.scheme lowercaseString] isEqualToString:@"starlight"] ||
        ![[url.host lowercaseString] isEqualToString:@"launch"]) {
        return NO;
    }
    
    NSString* hostParam = nil;
    NSString* appParam = nil;
    NSURLComponents* components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    for (NSURLQueryItem* item in components.queryItems) {
        NSString* name = [item.name lowercaseString];
        if ([name isEqualToString:@"host"] || [name isEqualToString:@"pc"]) {
            hostParam = item.value;
        }
        else if ([name isEqualToString:@"app"] || [name isEqualToString:@"game"]) {
            appParam = item.value;
        }
    }
    
    if (hostParam.length == 0 || appParam.length == 0) {
        Log(LOG_W, @"Ignoring launch URL without host and app: %@", url);
        return NO;
    }
    
    Log(LOG_I, @"Received launch URL for host '%@', app '%@'", hostParam, appParam);
    _pendingLaunchHost = hostParam;
    _pendingLaunchApp = appParam;
    [[NSNotificationCenter defaultCenter] postNotificationName:@"StarlightPendingLaunch" object:nil];
    return YES;
}

// A game tapped in Spotlight (StarlightSpotlight in StarlightHome.swift): open its game page
- (BOOL)application:(UIApplication *)application continueUserActivity:(NSUserActivity *)userActivity restorationHandler:(void (^)(NSArray<id<UIUserActivityRestoring>> * _Nullable))restorationHandler {
    return [self handleUserActivity:userActivity];
}

- (BOOL)handleUserActivity:(NSUserActivity*)userActivity {
#if !TARGET_OS_TV
    // Handoff from the user's other iPhone or iPad
    if ([[StarlightHandoff shared] handle:userActivity]) {
        return YES;
    }
#endif
    // CSSearchableItemActionType / CSSearchableItemActivityIdentifier
    if ([userActivity.activityType isEqualToString:@"com.apple.corespotlightitem"]) {
        NSString* identifier = userActivity.userInfo[@"kCSSearchableItemActivityIdentifier"];
        if ([identifier hasPrefix:@"game|"]) {
            [[NSUserDefaults standardUserDefaults] setObject:[identifier substringFromIndex:5] forKey:@"StarlightPendingOpenGame"];
            [[NSNotificationCenter defaultCenter] postNotificationName:@"StarlightOpenGame" object:nil];
            return YES;
        }
    }
    return NO;
}

// Handles starlight://launch?host=<PC UUID or name>&app=<app ID or name>
// The launch itself is performed by MainFrameViewController once the host list is available.
- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey,id> *)options {
    return [self queueLaunchFromURL:url];
}

#if !TARGET_OS_TV
#pragma mark - Orientation (Starlight)

static BOOL sStreamOrientationLocked = NO;

+ (UIInterfaceOrientationMask)freeOrientations {
    return [UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad
        ? UIInterfaceOrientationMaskAll : UIInterfaceOrientationMaskAllButUpsideDown;
}

+ (void)setStreamOrientationLocked:(BOOL)locked window:(UIWindow*)window {
    if (sStreamOrientationLocked == locked) {
        return;
    }
    sStreamOrientationLocked = locked;
    if (@available(iOS 16.0, *)) {
        [window.rootViewController setNeedsUpdateOfSupportedInterfaceOrientations];
        UIWindowScene* scene = window.windowScene;
        if (scene != nil) {
            UIInterfaceOrientationMask mask = locked ? UIInterfaceOrientationMaskLandscape : [self freeOrientations];
            UIWindowSceneGeometryPreferencesIOS* preferences = [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:mask];
            [scene requestGeometryUpdateWithPreferences:preferences errorHandler:^(NSError* error) {
                Log(LOG_W, @"Orientation update refused: %@", error);
            }];
        }
    }
}

// Asked by UIKit for every window, whatever the view controller hierarchy says
- (UIInterfaceOrientationMask)application:(UIApplication *)application supportedInterfaceOrientationsForWindow:(UIWindow *)window {
    return sStreamOrientationLocked ? UIInterfaceOrientationMaskLandscape : [AppDelegate freeOrientations];
}

// Every scene (the app's window and a connected TV) gets StarlightSceneDelegate
- (UISceneConfiguration *)application:(UIApplication *)application configurationForConnectingSceneSession:(UISceneSession *)connectingSceneSession options:(UISceneConnectionOptions *)options {
    UISceneConfiguration* configuration = [[UISceneConfiguration alloc] initWithName:nil sessionRole:connectingSceneSession.role];
    configuration.delegateClass = [StarlightSceneDelegate class];
    return configuration;
}

- (void)application:(UIApplication *)application performActionForShortcutItem:(UIApplicationShortcutItem *)shortcutItem completionHandler:(void (^)(BOOL succeeded))completionHandler {
    if ([shortcutItem.type isEqualToString:@"App"]) {
        [self handleShortcutItem:shortcutItem];
        completionHandler(YES);
        return;
    }
    [self handleShortcutItem:shortcutItem];
    _shortcutCompletionHandler = completionHandler;
}
#endif

- (void)applicationWillResignActive:(UIApplication *)application
{
    // Sent when the application is about to move from active to inactive state. This can occur for certain types of temporary interruptions (such as an incoming phone call or SMS message) or when the user quits the application and it begins the transition to the background state.
    // Use this method to pause ongoing tasks, disable timers, and throttle down OpenGL ES frame rates. Games should use this method to pause the game.
}

- (void)applicationDidEnterBackground:(UIApplication *)application
{
    // Use this method to release shared resources, save user data, invalidate timers, and store enough application state information to restore your application to its current state in case it is terminated later.
    // If your application supports background execution, this method is called instead of applicationWillTerminate: when the user quits.
}

- (void)applicationWillEnterForeground:(UIApplication *)application
{
    // Called as part of the transition from the background to the inactive state; here you can undo many of the changes made on entering the background.
}

- (void)applicationDidBecomeActive:(UIApplication *)application
{
    // Restart any tasks that were paused (or not yet started) while the application was inactive. If the application was previously in the background, optionally refresh the user interface.
}

- (void)applicationWillTerminate:(UIApplication *)application
{
    // Saves changes in the application's managed object context before the application terminates.
    [self saveContext];
}

- (void)saveContext
{
    NSManagedObjectContext *managedObjectContext = [self managedObjectContext];
    if (managedObjectContext != nil) {
        [managedObjectContext performBlock:^{
            if (![managedObjectContext hasChanges]) {
                return;
            }
            NSError *error = nil;
            if (![managedObjectContext save:&error]) {
                Log(LOG_E, @"Critical database error: %@, %@", error, [error userInfo]);
            }
            
#if TARGET_OS_TV
            NSData* dbData = [NSData dataWithContentsOfURL:[[[[NSFileManager defaultManager] URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask] lastObject] URLByAppendingPathComponent:DB_NAME]];
            [[NSUserDefaults standardUserDefaults] setObject:dbData forKey:DB_NAME];
#endif
        }];
    }
}

#pragma mark - Core Data stack

// Returns the managed object context for the application.
// If the context doesn't already exist, it is created and bound to the persistent store coordinator for the application.
- (NSManagedObjectContext *)managedObjectContext
{
    if (_managedObjectContext != nil) {
        return _managedObjectContext;
    }
    
    NSPersistentStoreCoordinator *coordinator = [self persistentStoreCoordinator];
    if (coordinator != nil) {
        _managedObjectContext = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSPrivateQueueConcurrencyType];
        [_managedObjectContext setPersistentStoreCoordinator:coordinator];
    }
    return _managedObjectContext;
}

// Returns the managed object model for the application.
// If the model doesn't already exist, it is created from the application's model.
- (NSManagedObjectModel *)managedObjectModel
{
    if (_managedObjectModel != nil) {
        return _managedObjectModel;
    }
    _managedObjectModel = [NSManagedObjectModel mergedModelFromBundles:nil];
    return _managedObjectModel;
}

// Returns the persistent store coordinator for the application.
// If the coordinator doesn't already exist, it is created and the application's store added to it.
- (NSPersistentStoreCoordinator *)persistentStoreCoordinator
{
    if (_persistentStoreCoordinator != nil) {
        return _persistentStoreCoordinator;
    }
    
    NSError *error = nil;
    _persistentStoreCoordinator = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:[self managedObjectModel]];
    NSDictionary *options = [NSDictionary dictionaryWithObjectsAndKeys:
                             [NSNumber numberWithBool:YES], NSMigratePersistentStoresAutomaticallyOption,
                             [NSNumber numberWithBool:YES], NSInferMappingModelAutomaticallyOption, nil];
    NSString* storeType;
    
#if TARGET_OS_TV
    // Use a binary store for tvOS since we will need exclusive access to the file
    // to serialize into NSUserDefaults.
    storeType = NSBinaryStoreType;
#else
    storeType = NSSQLiteStoreType;
#endif
    
    // We must ensure the persistent store is ready to opened
    [self preparePersistentStore];
    
    if (![_persistentStoreCoordinator addPersistentStoreWithType:storeType configuration:nil URL:[self getStoreURL] options:options error:&error]) {
        // Log the error
        Log(LOG_E, @"Critical database error: %@, %@", error, [error userInfo]);
        
        // Drop the database
        [self dropDatabase];
        
        // Try again
        return [self persistentStoreCoordinator];
    }
    
    return _persistentStoreCoordinator;
}

#pragma mark - Application's Documents directory

// Returns the URL to the application's Documents directory.
- (NSURL *)applicationDocumentsDirectory
{
    return [[[NSFileManager defaultManager] URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask] lastObject];
}

- (void) dropDatabase
{
    // Delete the file on disk
    [[NSFileManager defaultManager] removeItemAtURL:[self getStoreURL] error:nil];
    
#if TARGET_OS_TV
    // Also delete the copy in the NSUserDefaults on tvOS
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:DB_NAME];
#endif
}

- (void) preparePersistentStore
{
#if TARGET_OS_TV
    // On tvOS, we may need to inflate the DB from NSUserDefaults
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSString *cacheDirectory = [paths objectAtIndex:0];
    NSString *dbPath = [cacheDirectory stringByAppendingPathComponent:DB_NAME];
    
    // Always prefer the on disk version
    if (![[NSFileManager defaultManager] fileExistsAtPath:dbPath]) {
        // If that is unavailable, inflate it from NSUserDefaults
        NSData* data = [[NSUserDefaults standardUserDefaults] dataForKey:DB_NAME];
        if (data != nil) {
            Log(LOG_I, @"Inflating database from NSUserDefaults");
            [data writeToFile:dbPath atomically:YES];
        }
        else {
            Log(LOG_I, @"No database on disk or in NSUserDefaults");
        }
    }
    else {
        Log(LOG_I, @"Using cached database");
    }
#endif
}

- (NSURL*) getStoreURL {
#if TARGET_OS_TV
    // We use the cache folder to store our database on tvOS
    return [[[[NSFileManager defaultManager] URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask] lastObject] URLByAppendingPathComponent:DB_NAME];
#else
    return [[self applicationDocumentsDirectory] URLByAppendingPathComponent:DB_NAME];
#endif
}

@end

#if !TARGET_OS_TV
#pragma mark - Scenes (Starlight)

NSString* const StarlightExternalDisplayDidChangeNotification = @"StarlightExternalDisplayDidChange";

static __weak UIWindowScene* sExternalDisplayScene;

@implementation StarlightSceneDelegate

+ (UIWindowScene*)externalDisplayScene {
    return sExternalDisplayScene;
}

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    if (![scene isKindOfClass:[UIWindowScene class]]) {
        return;
    }
    UIWindowScene* windowScene = (UIWindowScene*)scene;
    
    if (![session.role isEqualToString:UIWindowSceneSessionRoleApplication]) {
        // A TV. Without a window iOS keeps mirroring; the stream adds one in Second Screen mode.
        Log(LOG_I, @"External display scene connected (%@)", session.role);
        sExternalDisplayScene = windowScene;
        [[NSNotificationCenter defaultCenter] postNotificationName:StarlightExternalDisplayDidChangeNotification object:nil];
        return;
    }
    
    AppDelegate* app = (AppDelegate*)[UIApplication sharedApplication].delegate;
    
    // Cold start from a link, a pinned game or Spotlight: queue it before the main screen
    // loads, so the main screen never shows
    for (UIOpenURLContext* context in connectionOptions.URLContexts) {
        [app queueLaunchFromURL:context.URL];
    }
    if (connectionOptions.shortcutItem != nil) {
        [app handleShortcutItem:connectionOptions.shortcutItem];
    }
    for (NSUserActivity* activity in connectionOptions.userActivities) {
        [app handleUserActivity:activity];
    }
    
    NSString* storyboard = [UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad ? @"iPad" : @"iPhone";
    UIWindow* window = [[UIWindow alloc] initWithWindowScene:windowScene];
    window.rootViewController = [[UIStoryboard storyboardWithName:storyboard bundle:nil] instantiateInitialViewController];
    self.window = window;
    app.window = window;
    [window makeKeyAndVisible];
}

- (void)sceneDidDisconnect:(UIScene *)scene {
    if (scene == sExternalDisplayScene) {
        Log(LOG_I, @"External display scene disconnected");
        sExternalDisplayScene = nil;
        [[NSNotificationCenter defaultCenter] postNotificationName:StarlightExternalDisplayDidChangeNotification object:nil];
    }
}

- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)URLContexts {
    AppDelegate* app = (AppDelegate*)[UIApplication sharedApplication].delegate;
    for (UIOpenURLContext* context in URLContexts) {
        [app queueLaunchFromURL:context.URL];
    }
}

- (void)scene:(UIScene *)scene continueUserActivity:(NSUserActivity *)userActivity {
    AppDelegate* app = (AppDelegate*)[UIApplication sharedApplication].delegate;
    [app handleUserActivity:userActivity];
}

- (void)windowScene:(UIWindowScene *)windowScene performActionForShortcutItem:(UIApplicationShortcutItem *)shortcutItem completionHandler:(void (^)(BOOL))completionHandler {
    AppDelegate* app = (AppDelegate*)[UIApplication sharedApplication].delegate;
    [app application:[UIApplication sharedApplication] performActionForShortcutItem:shortcutItem completionHandler:completionHandler];
}

@end
#endif
