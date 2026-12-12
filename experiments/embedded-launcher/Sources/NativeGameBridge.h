#import <Foundation/Foundation.h>
#import "NativeHUDOverlay.h"
NS_ASSUME_NONNULL_BEGIN
/// Experimental interop with the pinned ReSA 1.2.3 Host ABI v2; not a vendor SDK.
@interface NativeGameBridge : NSObject
+ (NSDictionary<NSString *,id> *)startOfflineAtRoot:(NSString *)root nickname:(NSString *)nickname NS_SWIFT_NAME(startOffline(atRoot:nickname:));
+ (NSDictionary<NSString *,id> *)startOnlineAtRoot:(NSString *)root nickname:(NSString *)nickname host:(NSString *)host port:(NSInteger)port NS_SWIFT_NAME(startOnline(atRoot:nickname:host:port:));
+ (void)requestStop;
+ (NSDictionary<NSString *,id> *)hostStatus;
+ (NSDictionary<NSString *,id> *)memoryStatus;
+ (void)showLoading:(double)progress message:(NSString *)message NS_SWIFT_NAME(showLoading(progress:message:));
+ (void)hideLoading;
+ (void)endPresentation;
+ (NSDictionary<NSString *,id> *)hudStatus;
@end
NS_ASSUME_NONNULL_END
