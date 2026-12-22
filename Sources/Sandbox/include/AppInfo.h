#import <Foundation/Foundation.h>

/// Returns the container's app identifier and display name for a path.
/// Keys: "identifier" (bundle ID or group ID), "name" (localized app name or identifier).
NSDictionary *sandbox_app_info(NSString *path);
