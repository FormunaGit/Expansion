//
//  Hotd0gShim.h
//  hotd0g - A sandbox escape for iOS 15.0 - 27.3 (RC).
//  Copyright (C) 2026 Simon Münch (lostfnm)
//  Licensed under the GNU General Public License v3.0 or later.
//

#ifndef Hotd0gShim_h
#define Hotd0gShim_h

#import <Foundation/Foundation.h>

void hd_set_logger(void (^log)(NSString *line));

NSDictionary *hd_connect(void);
NSDictionary *hd_grant(NSString *path);

NSDictionary *hd_status(NSString *path);
NSDictionary *hd_list(NSString *path);
NSDictionary *hd_read(NSString *path, unsigned long long offset, unsigned long long maxBytes);

NSDictionary *hd_write_file(NSString *path, NSData *data);
NSDictionary *hd_make_file(NSString *path);
NSDictionary *hd_make_dir(NSString *path);
NSDictionary *hd_remove(NSString *path);
NSDictionary *hd_rename(NSString *from, NSString *to);

NSDictionary *hd_identity(void);

NSDictionary *hd_fid_grant(NSString *path);
NSDictionary *hd_photos_grant(NSString *path);

#endif /* Hotd0gShim_h */
