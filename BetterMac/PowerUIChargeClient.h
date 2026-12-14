#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface BMCPowerUIChargeClient : NSObject
+ (BOOL)isSupported;
+ (nullable NSArray<NSNumber *> *)availableLimitsWithError:(NSError **)error;
+ (NSInteger)currentLimitWithError:(NSError **)error;
+ (BOOL)setLimit:(NSInteger)limit error:(NSError **)error;
+ (BOOL)applyLimit:(NSInteger)limit;
+ (nullable NSString *)lastErrorMessage;
@end

NS_ASSUME_NONNULL_END
