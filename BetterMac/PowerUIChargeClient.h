#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface BMCPowerUIChargeClient : NSObject
+ (BOOL)isSupported;
+ (nullable NSArray<NSNumber *> *)availableLimitsWithError:(NSError **)error;
+ (NSInteger)currentLimitWithError:(NSError **)error;
// Saved limit during macOS gauging, 0 when inactive or outside macOS 27, -1 if unavailable on macOS 27.
+ (NSInteger)gaugingLimit;
+ (BOOL)setLimit:(NSInteger)limit error:(NSError **)error;
+ (BOOL)applyLimit:(NSInteger)limit;
+ (nullable NSString *)lastErrorMessage;
@end

NS_ASSUME_NONNULL_END
