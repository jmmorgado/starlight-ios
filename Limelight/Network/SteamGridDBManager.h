//
//  SteamGridDBManager.h
//  Starlight
//
//  Downloads game artwork (cover, hero, logo, icon) and caches it on disk, keyed
//  by the game's name so the same game shares art across PCs. For each image:
//  the one picked in Edit Artwork, else Steam's own artwork (games with an appid),
//  else SteamGridDB (matched by hand, else by appid, else by name).
//  The SteamGridDB API key is stored in the Keychain, never in code.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Posted on the main queue each time a game's artwork finishes downloading
extern NSString* const SteamGridDBArtworkUpdatedNotification;

// Artwork kinds
extern NSString* const SteamGridDBKindGrid;   // vertical cover, 600x900
extern NSString* const SteamGridDBKindHero;   // wide background
extern NSString* const SteamGridDBKindLogo;   // transparent logo
extern NSString* const SteamGridDBKindIcon;   // square icon

@interface SteamGridDBManager : NSObject

+ (instancetype)sharedManager NS_SWIFT_NAME(shared());

// Stored in the Keychain. Setting nil or an empty string removes it.
@property (nonatomic, copy, nullable) NSString* apiKey;

- (BOOL)isConfigured;

// Path of a cached artwork file, or nil if it hasn't been downloaded
- (nullable NSString*)cachedPathForAppName:(NSString*)name kind:(NSString*)kind NS_SWIFT_NAME(cachedPath(appName:kind:));

// Downloads the artwork of one game in the background if it hasn't been fetched yet
// (used for Steam games that aren't on the PC, as they appear on screen)
- (void)ensureArtworkForAppName:(NSString*)name steamAppId:(unsigned long long)steamAppId NS_SWIFT_NAME(ensureArtwork(appName:steamAppId:));

// Downloads artwork for the given game names in the background, one game at a time.
// Games already fetched are skipped unless force is YES. Works without a SteamGridDB key
// for games with a Steam appid (Steam artwork only).
// Non-game entries such as "Desktop" are always skipped.
- (void)fetchArtworkForAppNames:(NSArray<NSString*>*)names
                          force:(BOOL)force
                     completion:(nullable void (^)(NSUInteger fetched, NSUInteger notFound, NSUInteger failed))completion;

// Same, with the Steam appid of each game that has one (name -> appid), for exact matches
- (void)fetchArtworkForAppNames:(NSArray<NSString*>*)names
                    steamAppIds:(nullable NSDictionary<NSString*, NSNumber*>*)steamAppIds
                          force:(BOOL)force
                     completion:(nullable void (^)(NSUInteger fetched, NSUInteger notFound, NSUInteger failed))completion;

// Removes all artwork and manual choices
/// The web address the cached picture came from (the one chosen in Edit Artwork, or the one downloaded), for
/// places that can't read the app's files, such as the Apple TV's Top Shelf. nil when unknown.
- (nullable NSString*)sourceURLForAppName:(NSString*)name kind:(NSString*)kind NS_SWIFT_NAME(sourceURL(appName:kind:));

/// For a picture cached before its address was kept: looks up SteamGridDB's first option (what the automatic
/// download takes) and keeps it. Completion on the main queue with the address, or nil.
- (void)resolveSourceURLForAppName:(NSString*)name kind:(NSString*)kind completion:(void (^)(NSString* _Nullable url))completion NS_SWIFT_NAME(resolveSourceURL(appName:kind:completion:));

- (void)clearCache;

/// Artwork from Steam and SteamGridDB is part of Starlight Pro (without it isConfigured is NO and every cached path
/// is nil, so games show the PC's covers). Pro was unlocked: gets what was asked for meanwhile. Pro went away: the
/// screens go back to the PC's covers; the files stay
- (void)proChanged;
// Reads the key from the Keychain again next time (it was removed or changed through iCloud)
- (void)reloadApiKey;

/// Matches and images picked on another device arrived from iCloud: download the games whose choices changed
- (void)applySyncedChoices;

#pragma mark - Manual artwork choices (completions run on the main queue)

// The SteamGridDB game this name is matched to: @{ @"id", @"name" }, or nil
- (nullable NSDictionary*)matchForAppName:(NSString*)name;

// Searches SteamGridDB games. Results: @[ @{ @"id", @"name", @"year" (may be empty), @"verified" } ], nil on failure
- (void)searchGames:(NSString*)term completion:(void (^)(NSArray<NSDictionary*>* _Nullable results))completion;

// Artwork available for the matched game: @[ @{ @"url", @"thumb" } ], nil on failure
- (void)artworkOptionsForAppName:(NSString*)name kind:(NSString*)kind completion:(void (^)(NSArray<NSDictionary*>* _Nullable options))completion;

// Matches the name to a specific SteamGridDB game (kept for future downloads) and downloads its artwork
- (void)setMatchForAppName:(NSString*)name gameId:(NSString*)gameId gameName:(NSString*)gameName completion:(nullable void (^)(BOOL ok))completion NS_SWIFT_NAME(setMatch(appName:gameId:gameName:completion:));

// Uses a specific image for one kind (kept for future downloads)
- (void)setArtworkForAppName:(NSString*)name kind:(NSString*)kind url:(NSString*)url completion:(nullable void (^)(BOOL ok))completion NS_SWIFT_NAME(setArtwork(appName:kind:url:completion:));

@end

NS_ASSUME_NONNULL_END
