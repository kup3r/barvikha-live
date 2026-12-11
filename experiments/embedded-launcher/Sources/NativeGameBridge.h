#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
/// Experimental interop with the pinned ReSA 1.2.3 Host ABI v2; not a vendor SDK.
@interface NativeGameBridge : NSObject
+ (NSDictionary<NSString *,id> *)startOfflineAtRoot:(NSString *)root nickname:(NSString *)nickname NS_SWIFT_NAME(startOffline(atRoot:nickname:));
+ (void)requestStop;
+ (NSDictionary<NSString *,id> *)hostStatus;
+ (NSDictionary<NSString *,id> *)memoryStatus;
@end
NS_ASSUME_NONNULL_END
