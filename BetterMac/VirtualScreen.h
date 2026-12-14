#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@interface BMCVirtualScreen : NSObject
+ (BOOL)isAvailable;
- (nullable instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height;
@property(nonatomic, readonly) CGDirectDisplayID displayID;
@end
NS_ASSUME_NONNULL_END
