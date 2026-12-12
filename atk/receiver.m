#import <Foundation/Foundation.h>
#import <IOKit/hid/IOHIDManager.h>
#import <dlfcn.h>

typedef struct {
    uint8_t command;
    uint8_t value;
    uint8_t status;
    bool received;
} Reply;

static void receive(void *context, IOReturn result, void *sender, IOHIDReportType type,
                    uint32_t reportID, uint8_t *bytes, CFIndex length) {
    Reply *reply = context;
    if (result || reportID != 8 || length != 17 || bytes[0] != 8 ||
        bytes[1] != reply->command || bytes[2] || bytes[3] || bytes[4] || bytes[5] > 10) return;
    unsigned sum = 0;
    for (int i = 0; i < 17; ++i) sum += bytes[i];
    if ((sum & 255) != 0x55) return;
    reply->value = bytes[6];
    reply->status = bytes[7];
    reply->received = true;
}

static Reply query(IOHIDDeviceRef device, uint8_t command, Reply *reply) {
    *reply = (Reply){ .command = command };
    uint8_t request[17] = {8, command};
    request[16] = 0x55 - 8 - command;
    IOReturn result = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 8, request, sizeof(request));
    if (result) {
        fprintf(stderr, "HID output failed: 0x%x\n", result);
        return *reply;
    }
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + 0.45;
    while (!reply->received) {
        CFTimeInterval remaining = deadline - CFAbsoluteTimeGetCurrent();
        if (remaining <= 0) break;
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, remaining, true);
    }
    return *reply;
}

static NSDictionary *readBattery(BOOL *receiverPresent) {
    IOHIDManagerRef manager = IOHIDManagerCreate(kCFAllocatorDefault, 0);
    IOHIDManagerSetDeviceMatching(manager, (__bridge CFDictionaryRef)@{
        @"VendorID": @0x373b, @"ProductID": @0x11fe, @"PrimaryUsagePage": @0xff05, @"Transport": @"USB"
    });
    NSSet *devices = CFBridgingRelease(IOHIDManagerCopyDevices(manager));
    if (receiverPresent) *receiverPresent = devices.count > 0;
    NSDictionary *reading = nil;
    for (id entry in devices) {
        IOHIDDeviceRef device = (__bridge IOHIDDeviceRef)entry;
        IOReturn result = IOHIDDeviceOpen(device, 0);
        if (result) {
            fprintf(stderr, "HID open failed: 0x%x\n", result);
            continue;
        }
        uint8_t buffer[256];
        Reply reply = {0};
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
        IOHIDDeviceRegisterInputReportCallback(device, buffer, sizeof(buffer), receive, &reply);
        Reply online = query(device, 3, &reply);
        if (online.received && online.value == 1) {
            Reply battery = query(device, 4, &reply);
            if (battery.received && battery.value <= 100) {
                Reply model = query(device, 0x10, &reply);
                NSString *name = model.received && model.value == 1 && model.status == 15
                    ? @"ATK A9 Ultra Max 2.0" : @"ATK 2.4 GHz Mouse";
                reading = @{@"Name": name, @"Current Capacity": @(battery.value), @"Is Charging": @(battery.status == 1)};
            }
        }
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
        IOHIDDeviceClose(device, 0);
        if (reading) break;
    }
    CFRelease(manager);
    return reading;
}

static int publishBattery(void) {
    int (*create)(CFTypeRef *) = dlsym(RTLD_DEFAULT, "IOPSCreatePowerSource");
    int (*update)(CFTypeRef, CFDictionaryRef) = dlsym(RTLD_DEFAULT, "IOPSSetPowerSourceDetails");
    void (*releaseSource)(CFTypeRef) = dlsym(RTLD_DEFAULT, "IOPSReleasePowerSource");
    if (!create || !update || !releaseSource) return 2;

    CFTypeRef source = NULL;
    NSDictionary *previous = nil;
    NSURL *cacheURL = [[[NSURL fileURLWithPath:NSHomeDirectory()]
        URLByAppendingPathComponent:@"Library/Application Support/ATK Mouse Battery"]
        URLByAppendingPathComponent:@"last-reading.plist"];
    for (;;) {
        @autoreleasepool {
            BOOL receiverPresent = NO;
            NSDictionary *reading = readBattery(&receiverPresent);
            if (reading) {
                if (![previous isEqualToDictionary:reading])
                    [reading writeToURL:cacheURL error:NULL];
            } else if (receiverPresent) {
                // A sleeping mouse can stop replying while the receiver stays plugged in.
                NSDictionary *cached = previous ?: [NSDictionary dictionaryWithContentsOfURL:cacheURL];
                if (cached)
                    reading = @{@"Name": cached[@"Name"], @"Current Capacity": cached[@"Current Capacity"],
                                @"Is Charging": @NO};
            } else {
                // The next connection should supply its own initial reading.
                [[NSFileManager defaultManager] removeItemAtURL:cacheURL error:NULL];
            }
            if (reading && ![previous isEqualToDictionary:reading]) {
                if (!source && create(&source)) return 3;
                NSMutableDictionary *details = [reading mutableCopy];
                [details addEntriesFromDictionary:@{
                    @"Type": @"Accessory Source",
                    @"Transport Type": @"USB",
                    @"Accessory Category": @"Mouse",
                    @"Accessory Identifier": @"E852AC14-6BC5-4CFD-B70D-09EBC880E127",
                    @"Vendor ID": @0x373b, @"Product ID": @0x11fe,
                    @"Max Capacity": @100, @"Is Present": @YES,
                    @"Power Source State": [reading[@"Is Charging"] boolValue] ? @"AC Power" : @"Battery Power"
                }];
                if (update(source, (__bridge CFDictionaryRef)details)) {
                    releaseSource(source);
                    return 4;
                }
                previous = reading;
            } else if (!reading && source) {
                releaseSource(source);
                source = NULL;
                previous = nil;
            }
        }
        [NSThread sleepForTimeInterval:30];
    }
}

int main(int argc, const char *argv[]) {
    if (argc == 2 && strcmp(argv[1], "--publish") == 0) return publishBattery();
    @autoreleasepool {
        NSDictionary *reading = readBattery(NULL);
        if (!reading) {
            fputs("No valid battery reading from an online ATK receiver.\n", stderr);
            return 1;
        }
        NSLog(@"%@", reading);
    }
    return 0;
}
