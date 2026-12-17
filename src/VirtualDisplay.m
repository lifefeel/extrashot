#import "VirtualDisplay.h"

// Resolve the private CoreGraphics classes at runtime. No global display
// configuration changes: macOS removes the screen when the owner exits.
@interface NSObject (ESVirtualDisplay)
- (instancetype)initWithDescriptor:(id)descriptor;
- (instancetype)initWithWidth:(unsigned)width height:(unsigned)height refreshRate:(double)rate;
- (BOOL)applySettings:(id)settings;
@end

NSObject *ESCreateVirtualDisplay(unsigned width, unsigned height) {
    @autoreleasepool {
        @try {
            id descriptor = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
            id settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
            Class display = NSClassFromString(@"CGVirtualDisplay");
            Class mode = NSClassFromString(@"CGVirtualDisplayMode");
            if (!descriptor || !settings || !display || !mode) return nil;

            [descriptor setValue:@"ExtraShot" forKey:@"name"];
            [descriptor setValue:@(0x4558) forKey:@"vendorID"];
            [descriptor setValue:@1112 forKey:@"productID"];
            [descriptor setValue:@1 forKey:@"serialNum"];
            [descriptor setValue:@(width * 2) forKey:@"maxPixelsWide"];
            [descriptor setValue:@(height * 2) forKey:@"maxPixelsHigh"];
            NSSize size = NSMakeSize(width / 5.0, height / 5.0);
            [descriptor setValue:[NSValue valueWithSize:size] forKey:@"sizeInMillimeters"];
            [descriptor setValue:dispatch_get_main_queue() forKey:@"queue"];

            id resolution = [[mode alloc] initWithWidth:width height:height refreshRate:60];
            if (!resolution) return nil;
            [settings setValue:@[resolution] forKey:@"modes"];
            [settings setValue:@1 forKey:@"hiDPI"];
            id screen = [[display alloc] initWithDescriptor:descriptor];
            return [screen applySettings:settings] ? screen : nil;
        } @catch (NSException *exception) {
            NSLog(@"ExtraShot: virtual display unavailable (%@)", exception.name);
            return nil;
        }
    }
}

#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>

BOOL ESSetPanelEnabled(unsigned panel, BOOL enabled) {
    typedef CGError (*Configure)(CGDisplayConfigRef, CGDirectDisplayID, bool);
    Configure configure = (Configure)dlsym(RTLD_DEFAULT, "CGSConfigureDisplayEnabled");
    if (!configure || CGDisplayIsBuiltin(panel) != 1) return NO;
    if (enabled && CGDisplayIsOnline(panel) == 1) return YES;
    if (!enabled) {
        CGDirectDisplayID ids[32];
        uint32_t count = 0;
        if (CGGetActiveDisplayList(32, ids, &count) != kCGErrorSuccess) return NO;
        BOOL alternate = NO;
        for (uint32_t i = 0; i < count; i++) {
            if (CGDisplayIsBuiltin(ids[i]) == 0 && CGDisplayIsInMirrorSet(ids[i]) == 0)
                alternate = YES;
        }
        if (!alternate || CGDisplayIsActive(panel) != 1) return NO;
    }

    CGDisplayConfigRef config = NULL;
    if (CGBeginDisplayConfiguration(&config) != kCGErrorSuccess) return NO;
    if (configure(config, panel, enabled) != kCGErrorSuccess) {
        CGCancelDisplayConfiguration(config);
        return NO;
    }
    return CGCompleteDisplayConfiguration(config, kCGConfigureForAppOnly) == kCGErrorSuccess;
}
