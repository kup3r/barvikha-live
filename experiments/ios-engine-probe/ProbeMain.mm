#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

// Experimental interop derived from the pinned 1.2.3 binary. Not a vendor SDK.
// Only the offline path is exercised; no account or online-access checks are patched.
struct HostArgs80 {
    uint32_t size;
    uint32_t reserved;
    const char *documentsRoot;
    const char *nickname;
    const char *host;
    const char *optional32;
    const char *optional40;
    const char *optional48;
    uint32_t port;
    uint8_t offline;
    uint8_t padding[3];
    void *reserved64;
    void *reserved72;
};
static_assert(sizeof(HostArgs80)==80,"Wrong ABI size");
static_assert(offsetof(HostArgs80,offline)==60,"Wrong offline flag offset");
static_assert(offsetof(HostArgs80,port)==56,"Wrong port offset");

@interface ProbeDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) UITextView *logView;
@property(nonatomic,strong) NSMutableDictionary *report;
@property(nonatomic,copy) NSString *gameRoot;
@end

@implementation ProbeDelegate {
    void *_engine;
    int (*_configure)(const char *);
    int (*_bootstrapReady)(void);
    const char *(*_bootstrapStatus)(void);
    const void *(*_getApi)(uint32_t);
    int (*_canStart)(void);
    int (*_start)(const HostArgs80 *);
    int (*_copyStatus)(void *,size_t);
    const char *(*_stateToken)(uint32_t);
    uint64_t (*_generation)(void);
    int (*_stop)(void);
}
- (void)persist {
    NSString *path=[NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject stringByAppendingPathComponent:@"engine-probe.json"];
    NSData *data=[NSJSONSerialization dataWithJSONObject:self.report options:NSJSONWritingPrettyPrinted error:nil];
    [data writeToFile:path atomically:YES];
    self.logView.text=[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding];
    NSLog(@"ENGINE_PROBE %@",self.report);
}
- (void)snapshot {
    if(_copyStatus){
        uint8_t bytes[64]={0};
        int copied=_copyStatus(bytes,sizeof(bytes));
        uint32_t words[7]={0};memcpy(words,bytes,sizeof(words));
        if(copied && words[0]==28 && words[1]==2){
            self.report[@"statusABI"]=@(words[1]);self.report[@"engineABI"]=@(words[2]);
            self.report[@"hostState"]=@(words[3]);self.report[@"lastResult"]=@(words[4]);
            const char *token=_stateToken?_stateToken(words[3]):nullptr;
            if(token)self.report[@"stateToken"]=[NSString stringWithUTF8String:token]?:@"invalid-UTF8";
            self.report[@"canStartFlag"]=@(bytes[20]);self.report[@"hostActiveFlag"]=@(bytes[22]);
        }else self.report[@"statusCopyResult"]=@(copied);
    }
    if(_generation)self.report[@"runGeneration"]=@(_generation());
    self.report[@"windows"]=@([UIApplication sharedApplication].windows.count);
    [self persist];
}
- (void)loadEngine {
    NSString *frameworks=[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks"];
    NSString *root=NSProcessInfo.processInfo.environment[@"BARVIKHA_GAME_ROOT"];
    if(!root.length)root=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
    self.gameRoot=root;
    [NSFileManager.defaultManager createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:nil];
    setenv("GAMEFILES",[[root stringByAppendingString:@"/"] UTF8String],1);
    self.report[@"gameRoot"]=root;
    for(NSString *name in @[@"bass",@"alloader"]){
        NSString *path=[frameworks stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.framework/%@",name,name]];
        void *handle=dlopen(path.UTF8String,RTLD_NOW|RTLD_GLOBAL);
        if(!handle){const char *error=dlerror();self.report[[name stringByAppendingString:@"LoadError"]]=error?[NSString stringWithUTF8String:error]:@"unknown";}
    }
    NSString *path=[frameworks stringByAppendingPathComponent:@"alyn_resa.framework/alyn_resa"];
    _engine=dlopen(path.UTF8String,RTLD_NOW|RTLD_GLOBAL);
    if(!_engine){const char *error=dlerror();self.report[@"loadError"]=error?[NSString stringWithUTF8String:error]:@"unknown";[self persist];return;}
#define BIND(VAR,NAME,TYPE) VAR=reinterpret_cast<TYPE>(dlsym(_engine,NAME))
    BIND(_configure,"ReSAIOSConfigureDocumentsRoot",int(*)(const char *));
    BIND(_bootstrapReady,"ReSAIOSBootstrapReady",int(*)(void));
    BIND(_bootstrapStatus,"ReSAIOSBootstrapStatus",const char *(*)(void));
    BIND(_getApi,"ReSAIOSEngineGetApi",const void *(*)(uint32_t));
    BIND(_canStart,"ReSAIOSHostCanStart",int(*)(void));
    BIND(_start,"ReSAIOSHostStart",int(*)(const HostArgs80 *));
    BIND(_copyStatus,"ReSAIOSHostCopyStatus",int(*)(void *,size_t));
    BIND(_stateToken,"ReSAIOSHostStateToken",const char *(*)(uint32_t));
    BIND(_generation,"ReSAIOSHostRunGeneration",uint64_t(*)(void));
    BIND(_stop,"ReSAIOSHostRequestStop",int(*)(void));
#undef BIND
    if(!_configure||!_getApi||!_start||!_canStart){self.report[@"loadError"]=@"Required pinned ABI exports missing";[self persist];return;}
    const void *api=_getApi(2);uint32_t header[2]={0};if(api)memcpy(header,api,sizeof(header));
    if(!api||header[0]<32||header[1]!=2){self.report[@"loadError"]=@"Engine API v2 header rejected";[self persist];return;}
    self.report[@"apiSize"]=@(header[0]);self.report[@"apiVersion"]=@(header[1]);
    self.report[@"configureResult"]=@(_configure(root.UTF8String));
    if(_bootstrapReady)self.report[@"bootstrapReady"]=@(_bootstrapReady());
    if(_bootstrapStatus){const char *s=_bootstrapStatus();if(s)self.report[@"bootstrapStatus"]=[NSString stringWithUTF8String:s]?:@"invalid-UTF8";}
    self.report[@"canStart"] = @(_canStart());
    // Research-only, read-only getter for the last resource preflight error.
    // Address and instructions were checked in the pinned 1.2.3 image. This is
    // not an exported SDK function and is never used by the shipping launcher.
    Dl_info imageInfo={};
    if(dladdr(reinterpret_cast<const void *>(_getApi),&imageInfo) && imageInfo.dli_fbase){
        const uint8_t expected[]={0x88,0x91,0x00,0xf0,0x08,0x81,0x36,0x91,0x09,0x5d,0x40,0x39};
        auto address=reinterpret_cast<const uint8_t *>(imageInfo.dli_fbase)+0x166be0;
        if(memcmp(address,expected,sizeof(expected))==0){
            auto lastResourceError=reinterpret_cast<const char *(*)(void)>(const_cast<uint8_t *>(address));
            const char *message=lastResourceError();
            if(message)self.report[@"resourcePreflightError"]=[NSString stringWithUTF8String:message]?:@"invalid-UTF8";
        }
    }
    [self snapshot];
    if([NSProcessInfo.processInfo.environment[@"BARVIKHA_OFFLINE_START"]isEqualToString:@"1"]){
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{[self startOffline];});
    }
}
- (void)startOffline {
    if(!_engine||!_canStart||!_start){self.report[@"startError"]=@"Engine not loaded";[self persist];return;}
    if(!_canStart()){self.report[@"startError"]=@"Native game-data validation rejected this root";[self snapshot];return;}
    HostArgs80 arguments={};arguments.size=sizeof(arguments);arguments.documentsRoot=self.gameRoot.UTF8String;arguments.nickname="Kuper_Test";arguments.offline=1;
    self.report[@"offlineOnly"]=@YES;self.report[@"startRequested"]=@YES;[self persist];
    self.report[@"startResult"]=@(_start(&arguments));
    [self snapshot];
}
- (void)stopEngine {if(_stop)self.report[@"stopResult"]=@(_stop());[self snapshot];}
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.report=[@{@"probeVersion":@1,@"vendorVersion":@"1.2.3",@"experimental":@YES,@"gameWorldConfirmed":@NO} mutableCopy];
    self.window=[[UIWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *controller=[UIViewController new];controller.view.backgroundColor=[UIColor colorWithWhite:0.07 alpha:1];
    self.logView=[[UITextView alloc]initWithFrame:CGRectInset(self.window.bounds,30,30)];self.logView.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;self.logView.editable=NO;self.logView.font=[UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];self.logView.textColor=UIColor.whiteColor;self.logView.backgroundColor=UIColor.clearColor;
    [controller.view addSubview:self.logView];self.window.rootViewController=controller;[self.window makeKeyAndVisible];[self persist];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{[self loadEngine];});
    [NSTimer scheduledTimerWithTimeInterval:5 repeats:YES block:^(NSTimer *timer){[self snapshot];}];
    return YES;
}
@end
int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(ProbeDelegate.class));}}
