#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
/// Own iOS presentation/input adapter. It does not replace engine functions.
@interface BarvikhaHUDOverlayView : UIView
@property(nonatomic,copy,nullable) void (^touchSink)(int type,int identifier,int x,int y);
@property(nonatomic,readonly) NSUInteger spriteCount;
@property(nonatomic,readonly) BOOL modal;
@property(nonatomic,readonly) NSUInteger loadedImageCount;
@property(nonatomic,readonly) NSArray<NSString *> *missingImageNames;
- (BOOL)applySnapshot:(NSDictionary *)snapshot NS_SWIFT_NAME(apply(snapshot:));
- (BOOL)capturesPoint:(CGPoint)point NS_SWIFT_NAME(captures(point:));
- (void)routeTouchType:(int)type identifier:(int)identifier point:(CGPoint)point NS_SWIFT_NAME(routeTouch(type:identifier:point:));
@end

@interface BarvikhaNativeOverlay : NSObject
+ (void)showLoading:(double)progress message:(NSString *)message;
+ (void)hideLoading;
+ (void)hideAll;
+ (NSDictionary *)status;
@end

#ifdef __cplusplus
extern "C" {
#endif
int BarvikhaHUDSubmit(const char *json,size_t length);
#ifdef __cplusplus
}
#endif
NS_ASSUME_NONNULL_END
