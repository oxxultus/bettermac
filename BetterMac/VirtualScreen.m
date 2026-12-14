#import "VirtualScreen.h"

// These CoreGraphics classes are private. Resolve them only for an explicit preview.
@protocol BMCDescriptor <NSObject>
@property(copy) NSString *name;
@property(strong) dispatch_queue_t queue;
@property uint32_t maxPixelsWide, maxPixelsHigh, vendorID, productID, serialNum;
@property CGSize sizeInMillimeters;
@property CGPoint whitePoint, redPrimary, greenPrimary, bluePrimary;
@end

@protocol BMCSettings <NSObject>
@property uint32_t hiDPI;
@property(copy) NSArray *modes;
@end

@protocol BMCMode <NSObject>
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)rate;
@end

@protocol BMCScreen <NSObject>
- (instancetype)initWithDescriptor:(id<BMCDescriptor>)descriptor;
- (BOOL)applySettings:(id<BMCSettings>)settings;
@property(readonly) CGDirectDisplayID displayID;
@end

@implementation BMCVirtualScreen {
    id<BMCScreen> _screen;
}

+ (BOOL)isAvailable {
    Class screen = NSClassFromString(@"CGVirtualDisplay");
    Class descriptor = NSClassFromString(@"CGVirtualDisplayDescriptor");
    Class settings = NSClassFromString(@"CGVirtualDisplaySettings");
    Class mode = NSClassFromString(@"CGVirtualDisplayMode");
    for (NSString *key in @[@"setName:", @"setQueue:", @"setVendorID:", @"setProductID:", @"setSerialNum:",
                            @"setMaxPixelsWide:", @"setMaxPixelsHigh:", @"setSizeInMillimeters:",
                            @"setWhitePoint:", @"setRedPrimary:", @"setGreenPrimary:", @"setBluePrimary:"]) {
        if (![descriptor instancesRespondToSelector:NSSelectorFromString(key)]) return NO;
    }
    return [settings instancesRespondToSelector:@selector(setHiDPI:)] &&
           [settings instancesRespondToSelector:@selector(setModes:)] &&
           [mode instancesRespondToSelector:@selector(initWithWidth:height:refreshRate:)] &&
           [screen instancesRespondToSelector:@selector(initWithDescriptor:)] &&
           [screen instancesRespondToSelector:@selector(applySettings:)] &&
           [screen instancesRespondToSelector:@selector(displayID)];
}

- (nullable instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height {
    self = [super init];
    if (!self || width < 600 || height < 600 || width > 3072 || height > 3072 ||
        width * height > 3072 * 1728 || ![BMCVirtualScreen isAvailable]) return nil;
    @try {
        id<BMCDescriptor> descriptor = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
        descriptor.name = @"BetterMac HiDPI";
        descriptor.queue = dispatch_get_main_queue();
        descriptor.vendorID = 0x424D;
        descriptor.productID = 1;
        // One screen per app. A fresh serial on every preview leaves stale display profiles.
        descriptor.serialNum = 1;
        descriptor.maxPixelsWide = width * 2;
        descriptor.maxPixelsHigh = height * 2;
        descriptor.sizeInMillimeters = CGSizeMake(width * 25.4 / 110, height * 25.4 / 110);
        descriptor.whitePoint = CGPointMake(0.3127, 0.3290);
        descriptor.redPrimary = CGPointMake(0.64, 0.33);
        descriptor.greenPrimary = CGPointMake(0.30, 0.60);
        descriptor.bluePrimary = CGPointMake(0.15, 0.06);
        id<BMCMode> mode = [(id<BMCMode>)[NSClassFromString(@"CGVirtualDisplayMode") alloc]
            initWithWidth:width height:height refreshRate:60.0];
        if (!mode) return nil;
        id<BMCSettings> settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
        settings.hiDPI = 1;
        settings.modes = @[mode];
        _screen = [(id<BMCScreen>)[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:descriptor];
        if (![_screen applySettings:settings] || !_screen.displayID) return nil;
        _displayID = _screen.displayID;
    } @catch (NSException *exception) {
        return nil;
    }
    return self;
}
@end
