#import <Foundation/Foundation.h>
#import <IOKit/ps/IOPowerSources.h>
#import <dlfcn.h>

static BOOL changed = NO;

static void accessoryChanged(void *context) {
    changed = YES;
}

int main(void) {
    CFTypeRef (*copySources)(int) = dlsym(RTLD_DEFAULT, "IOPSCopyPowerSourcesByType");
    int (*create)(CFTypeRef *) = dlsym(RTLD_DEFAULT, "IOPSCreatePowerSource");
    int (*update)(CFTypeRef, CFDictionaryRef) = dlsym(RTLD_DEFAULT, "IOPSSetPowerSourceDetails");
    void (*releaseSource)(CFTypeRef) = dlsym(RTLD_DEFAULT, "IOPSReleasePowerSource");
    if (!copySources || !create || !update || !releaseSource) return 1;

    NSString *identifier = @"AA361747-F20B-489B-8F42-58210C700FD3";
    CFRunLoopSourceRef (*subscribe)(void (*)(void *), void *) =
        dlsym(RTLD_DEFAULT, "IOPSAccNotificationCreateRunLoopSource");
    CFRunLoopSourceRef notifications = subscribe ? subscribe(accessoryChanged, NULL) : NULL;
    if (notifications) {
        CFRunLoopAddSource(CFRunLoopGetCurrent(), notifications, kCFRunLoopDefaultMode);
        CFRelease(notifications);
    }
    CFTypeRef published = NULL;
    NSDictionary *lastDetails = nil;
    for (;;) {
        changed = NO;
        @autoreleasepool {
            // Reserve an empty slot before the keyboard reconnects.
            if (!published && create(&published) != 0) return 2;
            id snapshot = CFBridgingRelease(copySources(4));
            if (![snapshot isKindOfClass:NSArray.class]) return 4;
            BOOL keyboardFirst = NO;
            NSMutableDictionary *details = nil;
            for (NSDictionary *entry in snapshot) {
                if ([entry[@"Accessory Identifier"] isEqual:identifier]) keyboardFirst = YES;
                if ([entry[@"Name"] isEqual:@"HHKB PRO2 V2.2"] &&
                    [entry[@"Vendor ID"] isEqual:@1452] && [entry[@"Product ID"] isEqual:@544] &&
                    [entry[@"Accessory Category"] isEqual:@"Mouse"]) {
                    details = [entry mutableCopy];
                    break;
                }
            }
            if (details) {
                details[@"Name"] = @"HHKB Keyboard";
                details[@"Accessory Category"] = @"Keyboard";
                details[@"Accessory Identifier"] = identifier;
                // BatteryCenter keeps the first record for each power source ID.
                if (lastDetails && !keyboardFirst) [details removeObjectForKey:@"Power Source ID"];
                if (![lastDetails isEqualToDictionary:details]) {
                    if (update(published, (__bridge CFDictionaryRef)details) != 0) return 3;
                    // Immediately check the new record's position once powerd publishes it.
                    BOOL firstPublication = lastDetails == nil;
                    lastDetails = details;
                    if (firstPublication) continue;
                }
            } else if (lastDetails) {
                releaseSource(published);
                published = NULL;
                lastDetails = nil;
                continue;
            }
        }
        if (notifications) {
            CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + 2;
            while (!changed) {
                CFTimeInterval remaining = deadline - CFAbsoluteTimeGetCurrent();
                if (remaining <= 0) break;
                if (CFRunLoopRunInMode(kCFRunLoopDefaultMode, remaining, true) == kCFRunLoopRunFinished) {
                    [NSThread sleepForTimeInterval:remaining];
                    break;
                }
            }
        } else {
            [NSThread sleepForTimeInterval:2];
        }
    }
}
