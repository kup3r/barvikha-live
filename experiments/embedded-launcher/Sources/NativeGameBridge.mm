#import "NativeGameBridge.h"
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <mach/mach.h>
#include <sys/resource.h>

struct NativeHostArguments {
    uint32_t size,reserved;
    const char *root,*nickname,*host,*optional32,*optional40,*optional48;
    uint32_t port;
    uint8_t offline,padding[3];
    void *reserved64,*reserved72;
};
static_assert(sizeof(NativeHostArguments)==80,"Wrong host ABI");
static_assert(offsetof(NativeHostArguments,offline)==60,"Wrong offline offset");
static void *engine=nullptr;
static int(*stopHost)(void)=nullptr;
static NSString *retainedRoot,*retainedNickname,*retainedHost;

@implementation NativeGameBridge
+ (NSDictionary<NSString *,id> *)startOfflineAtRoot:(NSString *)root nickname:(NSString *)nickname {
    return [self startAtRoot:root nickname:nickname host:nil port:0 offline:YES];
}
+ (NSDictionary<NSString *,id> *)startOnlineAtRoot:(NSString *)root nickname:(NSString *)nickname host:(NSString *)host port:(NSInteger)port {
    if(host.length==0||host.length>253||port<1||port>65535||[host rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-"] invertedSet]].location!=NSNotFound)return @{@"started":@NO,@"error":@"Некорректный адрес сервера",@"offlineOnly":@NO};
    return [self startAtRoot:root nickname:nickname host:host port:port offline:NO];
}
+ (NSDictionary<NSString *,id> *)startAtRoot:(NSString *)root nickname:(NSString *)nickname host:(NSString *)host port:(NSInteger)port offline:(BOOL)offline {
    NSAssert(NSThread.isMainThread,@"Native launch requires the main thread");
    NSMutableDictionary *result=[@{@"started":@NO,@"gameWorldConfirmed":@NO,@"connectionConfirmed":@NO,@"offlineOnly":@(offline)} mutableCopy];
    if(!offline)result[@"endpoint"]=[NSString stringWithFormat:@"%@:%ld",host,(long)port];
    if(![root.lastPathComponent isEqualToString:@"Documents"]){result[@"error"]=@"Неверное имя корня ресурсов";return result;}
    NSString *frameworks=[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks"];
    if(!engine){
        for(NSString *name in @[@"bass",@"alloader"]){
            NSString *file=[frameworks stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.framework/%@",name,name]];
            dlopen(file.UTF8String,RTLD_NOW|RTLD_GLOBAL);
        }
        NSString *file=[frameworks stringByAppendingPathComponent:@"alyn_resa.framework/alyn_resa"];
        engine=dlopen(file.UTF8String,RTLD_NOW|RTLD_GLOBAL);
        if(!engine){const char *error=dlerror();result[@"error"]=error?[NSString stringWithUTF8String:error]:@"Движок не загрузился";return result;}
    }
    auto configure=reinterpret_cast<int(*)(const char *)>(dlsym(engine,"ReSAIOSConfigureDocumentsRoot"));
    auto api=reinterpret_cast<const void *(*)(uint32_t)>(dlsym(engine,"ReSAIOSEngineGetApi"));
    auto canStart=reinterpret_cast<int(*)(void)>(dlsym(engine,"ReSAIOSHostCanStart"));
    auto start=reinterpret_cast<int(*)(const NativeHostArguments *)>(dlsym(engine,"ReSAIOSHostStart"));
    auto copyStatus=reinterpret_cast<int(*)(void *,size_t)>(dlsym(engine,"ReSAIOSHostCopyStatus"));
    auto token=reinterpret_cast<const char *(*)(uint32_t)>(dlsym(engine,"ReSAIOSHostStateToken"));
    stopHost=reinterpret_cast<int(*)(void)>(dlsym(engine,"ReSAIOSHostRequestStop"));
    if(!configure||!api||!canStart||!start){result[@"error"]=@"Нет ожидаемых функций Host ABI v2";return result;}
    const void *table=api(2);uint32_t header[2]={};if(table)memcpy(header,table,sizeof(header));
    if(!table||header[0]<32||header[1]!=2){result[@"error"]=@"Неподдерживаемая версия Engine API";return result;}
    result[@"engineLoaded"]=@YES;result[@"engineABI"]=@2;
    result[@"configured"]=@(configure(root.UTF8String));
    setenv("GAMEFILES",[[root stringByAppendingString:@"/"] UTF8String],1);
    UIDevice.currentDevice.batteryMonitoringEnabled=YES;
    UIWindow *window=nil;
    for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){
        if([scene isKindOfClass:UIWindowScene.class])for(UIWindow *candidate in ((UIWindowScene *)scene).windows)if(candidate.isKeyWindow)window=candidate;
    }
    CGSize size=window?window.bounds.size:UIScreen.mainScreen.bounds.size;
    UIEdgeInsets insets=window?window.safeAreaInsets:UIEdgeInsetsZero;
    NSDictionary *hudDevice=@{@"batteryLevel":@(UIDevice.currentDevice.batteryLevel),
        @"safeLeft":@(size.width>0?insets.left/size.width:0),@"safeRight":@(size.width>0?insets.right/size.width:0),
        @"safeTop":@(size.height>0?insets.top/size.height:0),@"safeBottom":@(size.height>0?insets.bottom/size.height:0)};
    [[NSJSONSerialization dataWithJSONObject:hudDevice options:NSJSONWritingSortedKeys error:nil]
        writeToFile:[root stringByAppendingPathComponent:@"barvikha-device.json"] atomically:YES];
    int ready=canStart();result[@"canStart"]=@(ready);
    if(copyStatus&&token){uint8_t state[64]={};if(copyStatus(state,sizeof(state))){uint32_t fields[7]={};memcpy(fields,state,sizeof(fields));if(fields[0]==28&&fields[1]==2){const char *s=token(fields[3]);if(s)result[@"state"]=[NSString stringWithUTF8String:s];}}}
    if(!ready){
        NSString *log=[root stringByAppendingPathComponent:@"logcat/resa_debug.log"];
        NSString *text=[NSString stringWithContentsOfFile:log encoding:NSUTF8StringEncoding error:nil];
        NSString *diagnostic=nil;
        for(NSString *line in [text componentsSeparatedByString:@"\n"]){if([line containsString:@"preflight"]&&[line containsString:@"error="])diagnostic=line;}
        result[@"error"]=diagnostic?[diagnostic stringByReplacingOccurrencesOfString:root withString:@"<файлы игры>"]:@"Движок ещё не принимает этот формат кэша.";
    }else{
        retainedRoot=[root copy];retainedNickname=[nickname copy];retainedHost=[host copy];
        NativeHostArguments arguments={};arguments.size=sizeof(arguments);arguments.root=retainedRoot.UTF8String;arguments.nickname=retainedNickname.UTF8String;arguments.offline=offline?1:0;arguments.host=offline?nullptr:retainedHost.UTF8String;arguments.port=offline?0:(uint32_t)port;
        // No invented launcher session, launch proof or account token is sent.
        // The unmodified engine decides whether this online launch is allowed.
        int code=start(&arguments);result[@"startResult"]=@(code);result[@"started"]=@(code==0);
        if(code!=0)result[@"error"]=[NSString stringWithFormat:@"Движок отклонил %@-запуск: %d",offline?@"автономный":@"сетевой",code];
    }
    NSData *json=[NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingPrettyPrinted error:nil];
    [json writeToFile:[root stringByAppendingPathComponent:@"barvikha-engine-report.json"] atomically:YES];
    return result;
}
+ (void)showLoading:(double)progress message:(NSString *)message {[BarvikhaNativeOverlay showLoading:progress message:message];}
+ (void)hideLoading {[BarvikhaNativeOverlay hideLoading];}
+ (void)endPresentation {[BarvikhaNativeOverlay hideAll];}
+ (NSDictionary<NSString *,id> *)hudStatus {return [BarvikhaNativeOverlay status];}
+ (void)requestStop {[BarvikhaNativeOverlay hideAll];if(stopHost)stopHost();}
+ (NSDictionary<NSString *,id> *)memoryStatus {
    NSMutableDictionary *result=[NSMutableDictionary dictionary];
    struct rusage usage={};
    if(getrusage(RUSAGE_SELF,&usage)==0)result[@"peakResidentBytes"]=@((uint64_t)usage.ru_maxrss);
    task_vm_info_data_t info={};mach_msg_type_number_t count=TASK_VM_INFO_COUNT;
    if(task_info(mach_task_self(),TASK_VM_INFO,(task_info_t)&info,&count)==KERN_SUCCESS){
        result[@"residentBytes"]=@(info.resident_size);
        result[@"physicalFootprintBytes"]=@(info.phys_footprint);
    }
    return result;
}
+ (NSDictionary<NSString *,id> *)hostStatus {
    if(!engine)return @{@"available":@NO};
    auto copyStatus=reinterpret_cast<int(*)(void *,size_t)>(dlsym(engine,"ReSAIOSHostCopyStatus"));
    auto token=reinterpret_cast<const char *(*)(uint32_t)>(dlsym(engine,"ReSAIOSHostStateToken"));
    uint8_t bytes[64]={};uint32_t fields[7]={};
    if(!copyStatus||!copyStatus(bytes,sizeof(bytes)))return @{@"available":@NO};
    memcpy(fields,bytes,sizeof(fields));
    if(fields[0]!=28||fields[1]!=2)return @{@"available":@NO};
    NSMutableDictionary *result=[@{@"available":@YES,@"starting":@(bytes[21]!=0),@"active":@(bytes[22]!=0),@"lastResult":@((int32_t)fields[4])}mutableCopy];
    const char *name=token?token(fields[3]):nullptr;
    if(name)result[@"state"]=[NSString stringWithUTF8String:name];
    return result;
}
@end
