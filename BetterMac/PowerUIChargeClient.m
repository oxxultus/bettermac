#import "PowerUIChargeClient.h"
#import <dlfcn.h>

@protocol BMCPowerUISmartChargeClient <NSObject>
- (instancetype)initWithClientName:(NSString *)name;
- (NSArray<NSNumber *> *)availableChargeLimitsWithError:(NSError **)error;
- (NSUInteger)currentChargeLimit:(NSError **)error;
- (NSUInteger)isMCLCurrentlyEnabled:(NSError **)error;
- (BOOL)enableMCL:(NSError **)error;
- (BOOL)setMCLLimit:(uint8_t)limit error:(NSError **)error;
@end

@implementation BMCPowerUIChargeClient

static NSString *_lastErrorMessage;

+ (id<BMCPowerUISmartChargeClient>)client {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_NOW | RTLD_LOCAL);
    });
    Class cls = NSClassFromString(@"PowerUISmartChargeClient");
    if (![cls instancesRespondToSelector:@selector(initWithClientName:)] ||
        ![cls instancesRespondToSelector:@selector(currentChargeLimit:)] ||
        ![cls instancesRespondToSelector:@selector(availableChargeLimitsWithError:)] ||
        ![cls instancesRespondToSelector:@selector(isMCLCurrentlyEnabled:)] ||
        ![cls instancesRespondToSelector:@selector(enableMCL:)] ||
        ![cls instancesRespondToSelector:@selector(setMCLLimit:error:)]) return nil;
    return [(id<BMCPowerUISmartChargeClient>)[cls alloc] initWithClientName:@"BetterMac"];
}

+ (BOOL)isSupported {
    NSError *error = nil;
    [self currentLimitWithError:&error];
    return error == nil;
}

+ (NSArray<NSNumber *> *)availableLimitsWithError:(NSError **)error {
    return [[self client] availableChargeLimitsWithError:error];
}

+ (NSInteger)currentLimitWithError:(NSError **)error {
    id<BMCPowerUISmartChargeClient> client = [self client];
    if (!client) {
        if (error) *error = [NSError errorWithDomain:@"BetterMac.PowerUI" code:1 userInfo:@{NSLocalizedDescriptionKey: @"PowerUI 충전 제어를 사용할 수 없습니다."}];
        return 0;
    }
    return (NSInteger)[client currentChargeLimit:error];
}

+ (BOOL)setLimit:(NSInteger)limit error:(NSError **)error {
    if (limit < 20 || limit > 100) {
        if (error) *error = [NSError errorWithDomain:@"BetterMac.PowerUI" code:2 userInfo:@{NSLocalizedDescriptionKey: @"충전 제한은 20–100%여야 합니다."}];
        return NO;
    }
    return [[self client] setMCLLimit:(uint8_t)limit error:error];
}

+ (BOOL)applyLimit:(NSInteger)limit {
    NSError *error = nil;
    id<BMCPowerUISmartChargeClient> client = [self client];
    if (!client) {
        _lastErrorMessage = @"PowerUI 충전 제어를 사용할 수 없습니다.";
        return NO;
    }

    NSUInteger enabled = [client isMCLCurrentlyEnabled:&error];
    if (error) {
        _lastErrorMessage = error.localizedDescription;
        return NO;
    }
    if (enabled == 0) {
        BOOL activated = [client enableMCL:&error];
        if (!activated || error != nil) {
            _lastErrorMessage = error.localizedDescription ?: @"macOS 충전 제한을 활성화하지 못했습니다.";
            return NO;
        }
    }

    BOOL success = [self setLimit:limit error:&error];
    // Request acceptance does not establish physical enforcement. The app observes telemetry separately.
    _lastErrorMessage = error.localizedDescription;
    return success;
}

+ (NSString *)lastErrorMessage { return _lastErrorMessage; }

@end
