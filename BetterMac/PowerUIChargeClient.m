#import "PowerUIChargeClient.h"
#import <dlfcn.h>

@protocol BMCPowerUISmartChargeClient <NSObject>
- (instancetype)initWithClientName:(NSString *)name;
- (NSArray<NSNumber *> *)availableChargeLimitsWithError:(NSError **)error;
- (uint8_t)getMCLLimitWithError:(NSError **)error;
- (BOOL)smartChargingUIState:(NSUInteger *)state chargeLimit:(NSUInteger *)limit
     chargingOverrideAllowed:(BOOL *)allowed withError:(NSError **)error;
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
        ![cls instancesRespondToSelector:@selector(getMCLLimitWithError:)] ||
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
    // currentChargeLimit: reports the desktop (DEoC) limit, not the manual target.
    return (NSInteger)[client getMCLLimitWithError:error];
}

+ (NSInteger)gaugingLimit {
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion != 27) return 0;
    id<BMCPowerUISmartChargeClient> client = [self client];
    if (![client respondsToSelector:@selector(smartChargingUIState:chargeLimit:chargingOverrideAllowed:withError:)]) return -1;
    NSError *error = nil;
    NSUInteger state = 0, effective = 0;
    BOOL allowed = YES;
    BOOL ok = [client smartChargingUIState:&state chargeLimit:&effective
                  chargingOverrideAllowed:&allowed withError:&error];
    // Correlated with PowerUIAgent's ChargingUpForGauging on macOS 27.2.1.
    // A high battery level or a 100% effective limit alone is not evidence of gauging.
    const NSUInteger chargingUpForGauging = 18;
    if (!ok || error) return -1;
    if (state != chargingUpForGauging || effective != 100 || allowed) return 0;
    NSInteger manual = [client getMCLLimitWithError:&error];
    return !error && manual > 0 && manual <= 100 ? manual : -1;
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
    if (enabled != 0) {
        NSInteger configured = [client getMCLLimitWithError:&error];
        if (!error && configured == limit) return YES;
        error = nil;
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
