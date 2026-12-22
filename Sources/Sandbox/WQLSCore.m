//thanks wqfiles and hotdog

#import "WQAccess.h"
#import "Hotd0gShim.h"
#import <dirent.h>
#import <errno.h>
#import <fcntl.h>
#import <stdarg.h>
#import <string.h>
#import <sys/stat.h>
#import <unistd.h>

static NSMutableSet<NSString *> *AttemptedPaths(void) {
    static NSMutableSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ set = [NSMutableSet new]; });
    return set;
}

static NSLock *GrantLock(void) {
    static NSLock *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSLock new]; });
    return lock;
}

static NSString *GrantPath(NSString *path) {
    if ([path hasPrefix:@"/var/"]) return [@"/private" stringByAppendingString:path];
    return path;
}

/// Asks hotd0g for access to path, or to its parent folder.
static void EnsureGrant(NSString *path) {
    if (!path.length) return;
    NSArray<NSString *> *candidates = @[ GrantPath(path) ];
    NSString *parent = [path stringByDeletingLastPathComponent];
    if (parent.length && ![parent isEqualToString:path]) {
        candidates = [candidates arrayByAddingObject:GrantPath(parent)];
    }
    for (NSString *candidate in candidates) {
        NSLock *lock = GrantLock();
        [lock lock];
        BOOL tried = [AttemptedPaths() containsObject:candidate];
        if (!tried) [AttemptedPaths() addObject:candidate];
        [lock unlock];
        if (tried) continue;
        NSDictionary *result = hd_photos_grant(candidate) ?: @{};
        if ([result[@"ok"] boolValue]) return;
    }
}

BOOL wq_stat(NSString *path, struct stat *st) {
    if (!path.length || !st) return NO;
    const char *p = path.fileSystemRepresentation;
    if (!p) return NO;
    if (stat(p, st) == 0) return YES;
    int e = errno;
    if (e == EACCES || e == EPERM) {
        EnsureGrant(path);
        return stat(p, st) == 0;
    }
    return NO;
}

NSArray<NSString *> *wq_list(NSString *dir, NSString **errorText) {
    if (!dir.length) {
        if (errorText) *errorText = @"empty path";
        return nil;
    }
    const char *p = dir.fileSystemRepresentation;
    DIR *d = p ? opendir(p) : NULL;
    if (!d) {
        int e = errno;
        if (e == EACCES || e == EPERM) {
            EnsureGrant(dir);
            d = opendir(p);
            e = errno;
        }
        if (!d) {
            if (errorText) *errorText = @(strerror(e));
            return nil;
        }
    }
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    struct dirent *ent;
    while ((ent = readdir(d))) {
        if (!strcmp(ent->d_name, ".") || !strcmp(ent->d_name, "..")) continue;
        NSString *name = @(ent->d_name);
        if (name.length) [names addObject:name];
    }
    closedir(d);
    return names;
}

NSData *wq_read(NSString *path, NSUInteger maxBytes, NSString **errorText) {
    if (!path.length) {
        if (errorText) *errorText = @"empty path";
        return nil;
    }
    const char *p = path.fileSystemRepresentation;
    int fd = p ? open(p, O_RDONLY) : -1;
    if (fd < 0) {
        int e = errno;
        if (e == EACCES || e == EPERM) {
            EnsureGrant(path);
            fd = open(p, O_RDONLY);
            e = errno;
        }
        if (fd < 0) {
            if (errorText) *errorText = @(strerror(e));
            return nil;
        }
    }

    NSMutableData *data = [NSMutableData data];
    NSUInteger remaining = maxBytes ? maxBytes : NSUIntegerMax;
    const size_t chunkSize = 256 * 1024;
    uint8_t *buf = malloc(chunkSize);
    if (!buf) {
        close(fd);
        if (errorText) *errorText = @"out of memory";
        return nil;
    }
    int err = 0;
    while (remaining > 0) {
        size_t want = (size_t)MIN(remaining, (NSUInteger)chunkSize);
        ssize_t n = read(fd, buf, want);
        if (n < 0) {
            if (errno == EINTR) continue;
            err = errno;
            break;
        }
        if (n == 0) break;
        [data appendBytes:buf length:(NSUInteger)n];
        remaining -= (NSUInteger)n;
    }
    free(buf);
    close(fd);
    if (err) {
        if (errorText) *errorText = @(strerror(err));
        return nil;
    }
    return data;
}

NSArray<NSString *> *wq_enumerate(NSString *dir, int64_t maxInode,
                                  WQScanCancellation *cancellation,
                                  void (^progress)(int64_t done, int64_t total, NSUInteger found)) {
    (void)maxInode;
    (void)cancellation;
    (void)progress;
    NSArray<NSString *> *names = wq_list(dir, NULL);
    if (!names) return nil;
    NSMutableArray<NSString *> *paths = [NSMutableArray arrayWithCapacity:names.count];
    for (NSString *name in names) {
        [paths addObject:[dir stringByAppendingPathComponent:name]];
    }
    return paths;
}

BOOL wq_worse_query_available(void) {
    return NO;
}

void wq_log(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"[appnames] %@", line);
}
