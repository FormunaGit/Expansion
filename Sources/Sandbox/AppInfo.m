#import "AppInfo.h"
#import "WQLaunchServices.h"
#import <dlfcn.h>
#import <sys/xattr.h>

@interface LSApplicationProxy : NSObject
- (NSString *)bundleIdentifier;
- (NSString *)localizedName;
- (NSString *)displayName;
- (NSURL *)bundleURL;
- (NSURL *)dataContainerURL;
- (NSDictionary *)groupContainerURLs;
@end

@interface LSApplicationWorkspace : NSObject
+ (id)defaultWorkspace;
- (id)applicationForBundleIdentifier:(NSString *)bundleIdentifier;
- (NSArray *)allApplications;
@end

static NSDictionary<NSString *, NSString *> *gNameByPath;
static NSDictionary<NSString *, NSString *> *gNameByGroup;
static NSArray<NSString *> *gBundleIDs;
static NSDictionary<NSString *, NSString *> *gBundleNames;

static NSString *const kAppDataRoot = @"/private/var/mobile/Containers/Data/Application/";
static NSString *const kPluginDataRoot = @"/private/var/mobile/Containers/Data/PluginKitPlugin/";
static NSString *const kAppGroupRoot = @"/private/var/mobile/Containers/Shared/AppGroup/";

static NSString *PathKey(NSString *path) {
    if (!path.length) return @"";
    NSString *clean = [path stringByStandardizingPath];
    if ([clean hasPrefix:@"/var/"]) {
        clean = [@"/private" stringByAppendingString:clean];
    }
    while (clean.length > 1 && [clean hasSuffix:@"/"]) {
        clean = [clean substringToIndex:clean.length - 1];
    }
    return clean;
}

static void LoadMobileCoreServices(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_NOW);
        dlopen("/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_NOW);
    });
}

static NSString *NameFromBundle(NSURL *bundleURL) {
    if (![bundleURL isKindOfClass:[NSURL class]]) return nil;
    NSString *bundlePath = bundleURL.path;
    if (!bundlePath.length) return nil;
    for (NSString *sub in @[@"Info.plist", @"Contents/Info.plist"]) {
        NSString *plistPath = [bundlePath stringByAppendingPathComponent:sub];
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:plistPath];
        if (![info isKindOfClass:[NSDictionary class]]) continue;
        for (NSString *key in @[@"CFBundleDisplayName", @"CFBundleName"]) {
            id value = info[key];
            if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0) {
                return value;
            }
        }
    }
    return nil;
}

static NSString *ProxyName(id proxy) {
    if (!proxy) return nil;
    @try {
        for (NSString *key in @[@"localizedName", @"displayName"]) {
            SEL sel = NSSelectorFromString(key);
            if ([proxy respondsToSelector:sel]) {
                id value = [proxy performSelector:sel];
                if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0) {
                    return value;
                }
            }
        }
        SEL bundleSel = NSSelectorFromString(@"bundleURL");
        if ([proxy respondsToSelector:bundleSel]) {
            id value = [proxy performSelector:bundleSel];
            NSString *name = NameFromBundle(value);
            if (name.length > 0) return name;
        }
    } @catch (NSException *ex) {
    }
    return nil;
}

static void BuildAppMaps(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        LoadMobileCoreServices();
        NSMutableDictionary<NSString *, NSString *> *byPath = [NSMutableDictionary dictionary];
        NSMutableDictionary<NSString *, NSString *> *byGroup = [NSMutableDictionary dictionary];
        NSMutableDictionary<NSString *, NSString *> *byBundle = [NSMutableDictionary dictionary];
        NSMutableArray<NSString *> *bundleIDs = [NSMutableArray array];

        Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
        id ws = wsClass ? [wsClass defaultWorkspace] : nil;
        NSArray *apps = nil;
        if (ws && [ws respondsToSelector:@selector(allApplications)]) {
            apps = [ws allApplications];
        }

        for (id proxy in apps) {
            @try {
                NSString *bundleID = nil;
                if ([proxy respondsToSelector:@selector(bundleIdentifier)]) {
                    bundleID = [proxy bundleIdentifier];
                }
                if (![bundleID isKindOfClass:[NSString class]] || !bundleID.length) continue;
                NSString *name = ProxyName(proxy);
                if (!name.length) continue;
                byBundle[bundleID] = name;
                [bundleIDs addObject:bundleID];

                if ([proxy respondsToSelector:@selector(dataContainerURL)]) {
                    id url = [proxy dataContainerURL];
                    if ([url isKindOfClass:[NSURL class]]) {
                        NSString *key = PathKey([(NSURL *)url path]);
                        if (key.length) byPath[key] = name;
                    }
                }
                if ([proxy respondsToSelector:@selector(groupContainerURLs)]) {
                    id groups = [proxy groupContainerURLs];
                    if ([groups isKindOfClass:[NSDictionary class]]) {
                        for (id groupID in (NSDictionary *)groups) {
                            if (![groupID isKindOfClass:[NSString class]]) continue;
                            id url = ((NSDictionary *)groups)[groupID];
                            if (byGroup[groupID] == nil) byGroup[groupID] = name;
                            if ([url isKindOfClass:[NSURL class]]) {
                                NSString *key = PathKey([(NSURL *)url path]);
                                if (key.length) byPath[key] = name;
                            }
                        }
                    }
                }
            } @catch (NSException *ex) {
            }
        }

        gNameByPath = [byPath copy];
        gNameByGroup = [byGroup copy];
        gBundleNames = [byBundle copy];
        gBundleIDs = [bundleIDs copy];
    });
}

static NSString *NameForIdentifier(NSString *identifier) {
    if (identifier.length == 0) return @"";
    // LaunchServices' own database has the installed app names (iOS 26/27).
    NSString *databaseName = wq_display_name(identifier);
    if (databaseName.length) return databaseName;

    BuildAppMaps();
    NSString *match = gBundleNames[identifier];
    if (match.length) return match;
    if ([identifier hasPrefix:@"group."]) {
        NSString *base = [identifier substringFromIndex:6];
        NSString *baseName = wq_display_name(base);
        if (baseName.length) return baseName;
        NSString *groupMatch = gNameByGroup[identifier];
        if (groupMatch.length) return groupMatch;
        match = gBundleNames[base];
        if (match.length) return match;
        NSString *bestID = nil;
        for (NSString *bundleID in gBundleIDs) {
            if ([base isEqualToString:bundleID] || [base hasPrefix:[bundleID stringByAppendingString:@"."]]) {
                if (!bestID || bundleID.length > bestID.length) bestID = bundleID;
            }
        }
        if (bestID) {
            match = gBundleNames[bestID];
            if (match.length) return match;
        }
    }
    Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
    id ws = wsClass ? [wsClass defaultWorkspace] : nil;
    if (ws && [ws respondsToSelector:@selector(applicationForBundleIdentifier:)]) {
        @try {
            id proxy = [ws applicationForBundleIdentifier:identifier];
            NSString *name = ProxyName(proxy);
            if (name.length) return name;
        } @catch (NSException *ex) {
        }
    }
    return identifier;
}

static NSString *NameForGroupIdentifier(NSString *groupID) {
    if (!groupID.length) return nil;
    NSString *base = [groupID hasPrefix:@"group."] ? [groupID substringFromIndex:6] : groupID;
    // Try the bundle ID itself and its parent prefixes (app extensions).
    NSArray<NSString *> *parts = [base componentsSeparatedByString:@"."];
    for (NSInteger n = (NSInteger)parts.count; n >= 2; n--) {
        NSString *prefix = [[parts subarrayWithRange:NSMakeRange(0, (NSUInteger)n)] componentsJoinedByString:@"."];
        NSString *name = wq_display_name(prefix);
        if (name.length) return name;
    }
    BuildAppMaps();
    NSString *mapped = gNameByGroup[groupID];
    if (mapped.length) return mapped;

    // Find the longest installed bundle ID that prefixes the group ID.
    NSMutableSet<NSString *> *candidateIDs = [NSMutableSet setWithArray:gBundleIDs];
    NSArray<NSString *> *paths = wq_ls_container_paths(nil) ?: @[];
    for (NSString *path in paths) {
        if (![path containsString:@"/Data/Application/"]) continue;
        NSString *bundleID = wq_bundle_id_for_container(path);
        if (bundleID.length) [candidateIDs addObject:bundleID];
    }
    NSString *bestID = nil;
    for (NSString *bundleID in candidateIDs) {
        if ([base isEqualToString:bundleID] || [base hasPrefix:[bundleID stringByAppendingString:@"."]]) {
            if (!bestID || bundleID.length > bestID.length) bestID = bundleID;
        }
    }
    if (bestID.length) {
        NSString *name = wq_display_name(bestID) ?: gBundleNames[bestID];
        if (name.length) return name;
    }

    // iOS does not record the owning app, so fall back to matching the last
    // group ID part against app names (group.com.apple.notes -> Notes).
    NSString *suffix = parts.lastObject.lowercaseString;
    if (suffix.length) {
        for (NSString *bundleID in candidateIDs) {
            NSString *name = wq_display_name(bundleID) ?: gBundleNames[bundleID];
            if (!name.length) continue;
            NSString *flat = [[name lowercaseString] stringByReplacingOccurrencesOfString:@" " withString:@""];
            if ([flat isEqualToString:suffix]) return name;
        }
    }
    return nil;
}

static NSString *IdentifierForPath(NSString *path) {
    if (path.length == 0) return @"";
    const char *p = path.fileSystemRepresentation;
    char buf[1024] = {0};
    ssize_t len = getxattr(p, "com.apple.containermanager.identifier", buf, sizeof(buf) - 1, 0, 0);
    if (len > 0) {
        NSString *ident = [[NSString alloc] initWithBytes:buf length:(NSUInteger)len encoding:NSUTF8StringEncoding];
        if (ident.length) return ident;
    }
    NSString *plist = [path stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"];
    NSDictionary *meta = [NSDictionary dictionaryWithContentsOfFile:plist];
    NSString *ident = meta[@"MCMMetadataIdentifier"];
    return ident ?: @"";
}

NSDictionary *sandbox_app_info(NSString *path) {
    NSString *key = PathKey(path);
    if (key.length == 0) return @{};

    // App Data folders: bundle ID and name from the LaunchServices database.
    if ([key hasPrefix:kAppDataRoot] || [key hasPrefix:kPluginDataRoot]) {
        NSString *bundleID = wq_bundle_id_for_container(key);
        if (bundleID.length) {
            NSString *name = wq_display_name(bundleID);
            if (!name.length) name = NameForIdentifier(bundleID);
            return @{ @"identifier": bundleID, @"name": name.length ? name : bundleID };
        }
    }

    // App Group folders: group ID from the database, then the app name.
    if ([key hasPrefix:kAppGroupRoot]) {
        NSString *groupID = wq_group_id_for_container(key);
        if (!groupID.length) groupID = IdentifierForPath(key);
        if (groupID.length) {
            NSString *name = NameForGroupIdentifier(groupID);
            if (!name.length) name = NameForIdentifier(groupID);
            return @{ @"identifier": groupID, @"name": name.length ? name : groupID };
        }
    }

    BuildAppMaps();
    NSString *mapped = gNameByPath[key];
    if (mapped.length) {
        NSString *identifier = IdentifierForPath(path);
        return @{ @"identifier": identifier.length ? identifier : mapped, @"name": mapped };
    }

    NSString *identifier = IdentifierForPath(path);
    if (identifier.length == 0) {
        // Nested paths still belong to the nearest mapped container.
        NSString *parent = key;
        while (parent.length > 1 && !mapped.length) {
            parent = [parent stringByDeletingLastPathComponent];
            mapped = gNameByPath[parent];
        }
        if (mapped.length) {
            return @{ @"identifier": mapped, @"name": mapped };
        }
        return @{};
    }
    NSString *name = NameForIdentifier(identifier);
    if (!name.length) name = identifier;
    return @{ @"identifier": identifier, @"name": name };
}
