#import "NativeHUDOverlay.h"
#import "NativePauseRenderer.h"
#import "NativeGameBridge.h"
#include <dlfcn.h>
#include <cmath>
#include <atomic>
static std::atomic_bool acceptsHUD{false};

static CGRect HUDRectFromDictionary(NSDictionary *d) { return CGRectMake([d[@"x"] doubleValue],[d[@"y"] doubleValue],[d[@"w"] doubleValue],[d[@"h"] doubleValue]); }
static BOOL FiniteRect(CGRect r) { return std::isfinite(r.origin.x)&&std::isfinite(r.origin.y)&&std::isfinite(r.size.width)&&std::isfinite(r.size.height)&&r.size.width>0&&r.size.height>0&&r.size.width<=8192&&r.size.height<=8192; }

@implementation BarvikhaHUDOverlayView {
    NSDictionary *_snapshot;
    NSMutableDictionary<NSString *,UIImage *> *_images;
    NSMapTable<UITouch *,NSNumber *> *_touches;
    int _nextTouch;
    NSMutableSet<NSString *> *_missing;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if((self=[super initWithFrame:frame])){
        self.opaque=NO;self.backgroundColor=UIColor.clearColor;self.multipleTouchEnabled=YES;
        _images=[NSMutableDictionary dictionary];_missing=[NSMutableSet set];_touches=[NSMapTable weakToStrongObjectsMapTable];_nextTouch=32;
    }return self;
}
- (NSUInteger)spriteCount { return [_snapshot[@"images"] count]; }
- (BOOL)modal { return [_snapshot[@"modal"] boolValue]; }
- (NSUInteger)loadedImageCount {return _images.count;}
- (NSArray<NSString *> *)missingImageNames {return _missing.allObjects;}
- (BOOL)applySnapshot:(NSDictionary *)snapshot {
    if(![snapshot isKindOfClass:NSDictionary.class])return NO;
    double w=[snapshot[@"width"] doubleValue],h=[snapshot[@"height"] doubleValue];
    NSArray *images=snapshot[@"images"],*regions=snapshot[@"regions"];
    if(!std::isfinite(w)||!std::isfinite(h)||w<=0||h<=0||w>8192||h>8192||![images isKindOfClass:NSArray.class]||![regions isKindOfClass:NSArray.class]||images.count>80||regions.count>64)return NO;
    for(NSDictionary *d in regions)if(![d isKindOfClass:NSDictionary.class]||!FiniteRect(HUDRectFromDictionary(d)))return NO;
    for(NSDictionary *d in images){
        if(![d isKindOfClass:NSDictionary.class]||!FiniteRect(HUDRectFromDictionary(d)))return NO;
        NSString *name=d[@"name"];
        if(![name isKindOfClass:NSString.class]||name.length>64||[name rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789_-"] invertedSet]].location!=NSNotFound)return NO;
        for(NSString *key in @[@"u",@"v",@"u2",@"v2",@"alpha",@"heading"]){if(d[key]&&!std::isfinite([d[key] doubleValue]))return NO;}
    }
    _snapshot=[snapshot copy];[self setNeedsDisplay];return YES;
}
- (BOOL)capturesPoint:(CGPoint)p {
    if(!_snapshot||self.hidden||self.bounds.size.width<=0||self.bounds.size.height<=0)return NO;
    if(self.modal)return YES;
    CGPoint q=CGPointMake(p.x*[_snapshot[@"width"] doubleValue]/self.bounds.size.width,p.y*[_snapshot[@"height"] doubleValue]/self.bounds.size.height);
    for(NSDictionary *d in _snapshot[@"regions"])if(CGRectContainsPoint(HUDRectFromDictionary(d),q))return YES;
    return NO;
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { return [self capturesPoint:point]; }
- (void)routeTouchType:(int)type identifier:(int)identifier point:(CGPoint)p {
    if(!self.touchSink||!_snapshot||self.bounds.size.width<=0||self.bounds.size.height<=0)return;
    // AL_Touch is the pinned loader's exported four-int event queue. Its Lua
    // event uses 2=down,3=move,1=up. These touches never enter the game's LOOK.
    double w=[_snapshot[@"touchWidth"] doubleValue],h=[_snapshot[@"touchHeight"] doubleValue];
    if(w<=0||h<=0)return;
    self.touchSink(type,identifier,(int)llround(p.x*w/self.bounds.size.width),(int)llround(p.y*h/self.bounds.size.height));
}
- (void)sendTouches:(NSSet<UITouch *> *)touches type:(int)type {
    for(UITouch *t in touches){
        NSNumber *identifier=[_touches objectForKey:t];
        if(type==2){identifier=@(_nextTouch++);[_touches setObject:identifier forKey:t];}
        if(!identifier)continue;
        [self routeTouchType:type identifier:identifier.intValue point:[t locationInView:self]];
        if(type==1)[_touches removeObjectForKey:t];
    }
    if(_touches.count==0)_nextTouch=32;
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {[self sendTouches:touches type:2];}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {[self sendTouches:touches type:3];}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {[self sendTouches:touches type:1];}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {[self sendTouches:touches type:1];}
- (UIImage *)image:(NSString *)name {
    UIImage *image=_images[name];
    if(!image){NSString *path=[NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:[NSString stringWithFormat:@"HUD/%@.png",name]];image=[UIImage imageWithContentsOfFile:path];if(image)_images[name]=image;else [_missing addObject:name];}
    return image;
}
- (void)drawRect:(CGRect)rect {
    if(!_snapshot)return;
    CGContextRef ctx=UIGraphicsGetCurrentContext();
    if([_snapshot[@"pause"] isKindOfClass:NSDictionary.class]){BarvikhaDrawPause(ctx,self.bounds,_snapshot[@"pause"]);return;}
    CGContextSaveGState(ctx);
    CGContextScaleCTM(ctx,self.bounds.size.width/[_snapshot[@"width"] doubleValue],self.bounds.size.height/[_snapshot[@"height"] doubleValue]);
    for(NSDictionary *d in _snapshot[@"images"]){
        UIImage *image=[self image:d[@"name"]];if(!image)continue;
        CGRect r=HUDRectFromDictionary(d);double u=[d[@"u"] doubleValue],v=[d[@"v"] doubleValue];
        double u2=d[@"u2"]?[d[@"u2"] doubleValue]:1,v2=d[@"v2"]?[d[@"v2"] doubleValue]:1;
        if(u2<=u||v2<=v)continue;
        CGContextSaveGState(ctx);
        [[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:[d[@"radius"] doubleValue]] addClip];
        CGRect full=CGRectMake(r.origin.x-u*r.size.width/(u2-u),r.origin.y-v*r.size.height/(v2-v),r.size.width/(u2-u),r.size.height/(v2-v));
        [image drawInRect:full blendMode:kCGBlendModeNormal alpha:d[@"alpha"]?[d[@"alpha"] doubleValue]:1];
        CGContextRestoreGState(ctx);
        if([d[@"radar"] boolValue]){
            double s=[_snapshot[@"height"] doubleValue]/591.0;
            CGPoint c=CGPointMake(r.origin.x+[d[@"playerU"] doubleValue]*r.size.width,r.origin.y+[d[@"playerV"] doubleValue]*r.size.height);
            double a=[d[@"heading"] doubleValue]*M_PI/180;
            CGContextSaveGState(ctx);CGContextTranslateCTM(ctx,c.x,c.y);CGContextRotateCTM(ctx,-a);
            UIBezierPath *p=[UIBezierPath bezierPath];[p moveToPoint:CGPointMake(0,-10*s)];[p addLineToPoint:CGPointMake(-7*s,7*s)];[p addLineToPoint:CGPointMake(7*s,7*s)];[p closePath];
            [UIColor.whiteColor setFill];[p fill];[UIColor.blackColor setStroke];p.lineWidth=1.4*s;[p stroke];CGContextRestoreGState(ctx);
            if([d[@"north"] boolValue]){
                CGRect badge=CGRectMake(CGRectGetMidX(r)-11*s,r.origin.y-8*s,22*s,22*s);
                [[UIColor colorWithWhite:0.08 alpha:0.95]setFill];[[UIBezierPath bezierPathWithOvalInRect:badge]fill];
                [@"N" drawInRect:CGRectInset(badge,6*s,3*s) withAttributes:@{NSFontAttributeName:[UIFont boldSystemFontOfSize:13*s],NSForegroundColorAttributeName:UIColor.whiteColor}];
            }
        }
    }
    CGContextRestoreGState(ctx);
}
@end

@interface BarvikhaOverlayController : UIViewController @end
@implementation BarvikhaOverlayController
- (BOOL)prefersStatusBarHidden{return YES;}
- (UIInterfaceOrientationMask)supportedInterfaceOrientations{return UIInterfaceOrientationMaskLandscape;}
@end
@interface BarvikhaOverlayWindow : UIWindow
@property(nonatomic,strong) BarvikhaHUDOverlayView *hud;
@property(nonatomic,strong) UIView *loading;
@end
@implementation BarvikhaOverlayWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if(!self.loading.hidden)return [super hitTest:point withEvent:event];
    return [self.hud capturesPoint:point]?[self.hud hitTest:point withEvent:event]:nil;
}
@end
static BarvikhaOverlayWindow *overlay;
static UILabel *loadingTitle,*loadingPercent;
static UIProgressView *loadingBar;
static UIActivityIndicatorView *loadingSpinner;
static void EnsureOverlay(void){
    NSCAssert(NSThread.isMainThread,@"Overlay requires main thread");
    if(overlay)return;
    UIWindowScene *scene=nil;
    for(UIScene *s in UIApplication.sharedApplication.connectedScenes)if([s isKindOfClass:UIWindowScene.class]&&s.activationState==UISceneActivationStateForegroundActive){scene=(UIWindowScene *)s;break;}
    if(!scene)return;
    overlay=[[BarvikhaOverlayWindow alloc]initWithWindowScene:scene];overlay.backgroundColor=UIColor.clearColor;
    BarvikhaOverlayController *controller=[BarvikhaOverlayController new];controller.view.backgroundColor=UIColor.clearColor;overlay.rootViewController=controller;
    overlay.hud=[[BarvikhaHUDOverlayView alloc]initWithFrame:overlay.bounds];overlay.hud.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    overlay.hud.touchSink=^(int type,int identifier,int x,int y){
        using Touch=void(*)(int,int,int,int);static Touch dispatch=nullptr;
        if(!dispatch)dispatch=reinterpret_cast<Touch>(dlsym(RTLD_DEFAULT,"AL_Touch"));
        if(dispatch)dispatch(type,identifier,x,y);
    };
    [controller.view addSubview:overlay.hud];overlay.hud.hidden=YES;
    overlay.loading=[[UIView alloc]initWithFrame:overlay.bounds];overlay.loading.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;overlay.loading.backgroundColor=UIColor.blackColor;
    UIImageView *background=[[UIImageView alloc]initWithImage:[UIImage imageNamed:@"engine_loading"]];background.contentMode=UIViewContentModeScaleAspectFill;background.clipsToBounds=YES;background.translatesAutoresizingMaskIntoConstraints=NO;
    [overlay.loading addSubview:background];[NSLayoutConstraint activateConstraints:@[[background.leadingAnchor constraintEqualToAnchor:overlay.loading.leadingAnchor],[background.trailingAnchor constraintEqualToAnchor:overlay.loading.trailingAnchor],[background.topAnchor constraintEqualToAnchor:overlay.loading.topAnchor],[background.bottomAnchor constraintEqualToAnchor:overlay.loading.bottomAnchor]]];
    loadingTitle=[UILabel new];loadingTitle.textColor=UIColor.whiteColor;loadingTitle.font=[UIFont fontWithName:@"TTNorms-Bold" size:19]?:[UIFont boldSystemFontOfSize:19];loadingTitle.translatesAutoresizingMaskIntoConstraints=NO;loadingTitle.adjustsFontSizeToFitWidth=YES;loadingTitle.minimumScaleFactor=0.65;
    loadingPercent=[UILabel new];loadingPercent.textColor=UIColor.whiteColor;loadingPercent.font=loadingTitle.font;loadingPercent.translatesAutoresizingMaskIntoConstraints=NO;
    loadingBar=[UIProgressView new];loadingBar.progressTintColor=[UIColor colorWithRed:0.94 green:0.72 blue:0.24 alpha:1];loadingBar.trackTintColor=[UIColor colorWithWhite:1 alpha:0.16];loadingBar.layer.cornerRadius=5;loadingBar.clipsToBounds=YES;loadingBar.translatesAutoresizingMaskIntoConstraints=NO;
    loadingSpinner=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];loadingSpinner.color=UIColor.whiteColor;loadingSpinner.translatesAutoresizingMaskIntoConstraints=NO;
    for(UIView *v in @[loadingTitle,loadingPercent,loadingBar,loadingSpinner])[overlay.loading addSubview:v];
    [NSLayoutConstraint activateConstraints:@[[loadingBar.centerXAnchor constraintEqualToAnchor:overlay.loading.centerXAnchor],[loadingBar.widthAnchor constraintEqualToAnchor:overlay.loading.widthAnchor multiplier:0.48],[NSLayoutConstraint constraintWithItem:loadingBar attribute:NSLayoutAttributeCenterY relatedBy:NSLayoutRelationEqual toItem:overlay.loading attribute:NSLayoutAttributeBottom multiplier:0.715 constant:0],[loadingBar.heightAnchor constraintEqualToConstant:10],[loadingTitle.leadingAnchor constraintEqualToAnchor:loadingBar.leadingAnchor],[loadingTitle.bottomAnchor constraintEqualToAnchor:loadingBar.topAnchor constant:-10],[loadingPercent.trailingAnchor constraintEqualToAnchor:loadingBar.trailingAnchor],[loadingPercent.centerYAnchor constraintEqualToAnchor:loadingTitle.centerYAnchor],[loadingSpinner.trailingAnchor constraintEqualToAnchor:loadingBar.trailingAnchor],[loadingSpinner.centerYAnchor constraintEqualToAnchor:loadingTitle.centerYAnchor]]];
    [NSLayoutConstraint activateConstraints:@[[loadingTitle.trailingAnchor constraintLessThanOrEqualToAnchor:loadingBar.trailingAnchor constant:-62]]];
    [controller.view addSubview:overlay.loading];overlay.loading.hidden=YES;
    [[NSNotificationCenter defaultCenter]addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){overlay.hidden=YES;}];
    [[NSNotificationCenter defaultCenter]addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){if(!overlay.hud.hidden||!overlay.loading.hidden)overlay.hidden=NO;}];
}
static void RaiseOverlay(void){
    CGFloat level=UIWindowLevelNormal;for(UIWindow *w in overlay.windowScene.windows)if(w!=overlay&&w.windowLevel>level)level=w.windowLevel;
    overlay.windowLevel=level+1;overlay.hidden=NO; // non-key: camera fingers can reach the game window
}
@implementation BarvikhaNativeOverlay
+ (void)showLoading:(double)progress message:(NSString *)message {
    acceptsHUD.store(true);
    EnsureOverlay();if(!overlay)return;
    overlay.loading.hidden=NO;overlay.hud.hidden=YES;loadingTitle.text=message;
    BOOL known=std::isfinite(progress)&&progress>=0;
    loadingPercent.hidden=!known;loadingBar.hidden=!known;
    if(known){loadingPercent.text=[NSString stringWithFormat:@"%.0f%%",fmin(1,progress)*100];loadingBar.progress=fmin(1,progress);[loadingSpinner stopAnimating];}
    else [loadingSpinner startAnimating];
    RaiseOverlay();
}
+ (void)hideLoading {overlay.loading.hidden=YES;if(overlay.hud.hidden)overlay.hidden=YES;}
+ (void)hideAll {acceptsHUD.store(false);overlay.hud.hidden=YES;overlay.loading.hidden=YES;overlay.hidden=YES;}
+ (NSDictionary *)status {return @{@"backend":@"UIKit",@"active":@(overlay&&!overlay.hidden&&!overlay.hud.hidden),@"sprites":@(overlay.hud.spriteCount),@"loadedImages":@(overlay.hud.loadedImageCount),@"missingImages":overlay.hud.missingImageNames?:@[]};}
@end

extern "C" __attribute__((used,visibility("default"))) int BarvikhaHUDSubmit(const char *json,size_t length){
    @autoreleasepool {
    if(!acceptsHUD.load())return 0;
    if(!json||length==0||length>131072)return 0;
    NSData *data=[NSData dataWithBytes:json length:length];
    NSDictionary *snapshot=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if(![snapshot isKindOfClass:NSDictionary.class])return 0;
    dispatch_async(dispatch_get_main_queue(),^{
        EnsureOverlay();if(!overlay)return;
        if([snapshot[@"command"] isEqual:@"exit"]){[BarvikhaNativeOverlay hideAll];[NativeGameBridge requestStop];return;}
        if([snapshot[@"active"] isEqual:@NO]){[BarvikhaNativeOverlay hideAll];return;}
        if(!acceptsHUD.load())return;
        if([snapshot[@"suspended"] boolValue]){overlay.hud.hidden=YES;overlay.loading.hidden=YES;overlay.hidden=YES;return;}
        if([overlay.hud applySnapshot:snapshot]){overlay.hud.hidden=NO;overlay.loading.hidden=YES;RaiseOverlay();}
    });return 1;
    }
}
