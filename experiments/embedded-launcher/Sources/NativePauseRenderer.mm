#import "NativePauseRenderer.h"
static UIColor *Gold(void){return [UIColor colorWithRed:0.98 green:0.77 blue:0.32 alpha:1];}
static CGRect PR(CGFloat x,CGFloat y,CGFloat w,CGFloat h){return CGRectMake(x,y,w,h);}
static void Label(NSString *value,CGRect rect,CGFloat size,BOOL bold,UIColor *color){
    NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];style.lineBreakMode=NSLineBreakByTruncatingTail;
    UIFont *font=[UIFont fontWithName:bold?@"TTNorms-Bold":@"TTNorms-ExtraLight" size:size]?:[UIFont systemFontOfSize:size weight:bold?UIFontWeightSemibold:UIFontWeightRegular];
    [value drawInRect:rect withAttributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:color?:UIColor.whiteColor,NSParagraphStyleAttributeName:style}];
}
static void Panel(CGRect rect,CGFloat radius,BOOL selected){
    UIBezierPath *path=[UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius];
    [[UIColor colorWithWhite:0.055 alpha:0.82]setFill];[path fill];
    if(selected){
        CGContextRef ctx=UIGraphicsGetCurrentContext();CGContextSaveGState(ctx);[path addClip];
        NSArray *colors=@[(id)[UIColor colorWithRed:0.91 green:0.66 blue:0.18 alpha:0.87].CGColor,(id)[UIColor colorWithRed:0.22 green:0.16 blue:0.06 alpha:0.3].CGColor];
        CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();CGGradientRef gradient=CGGradientCreateWithColors(space,(__bridge CFArrayRef)colors,nullptr);
        CGContextDrawLinearGradient(ctx,gradient,CGPointMake(rect.origin.x,rect.origin.y),CGPointMake(CGRectGetMaxX(rect),CGRectGetMaxY(rect)),0);
        CGGradientRelease(gradient);CGColorSpaceRelease(space);CGContextRestoreGState(ctx);
    }
    UIColor *stroke=selected?Gold():[UIColor colorWithWhite:0.8 alpha:0.25];[stroke setStroke];path.lineWidth=selected?1.4:0.8;[path stroke];
}
static void Symbol(NSString *name,CGRect r){UIImage *image=[UIImage systemImageNamed:name];[[image imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal]drawInRect:r];}
static NSString *Cash(id number){NSNumberFormatter *f=[NSNumberFormatter new];f.numberStyle=NSNumberFormatterDecimalStyle;f.groupingSeparator=@".";return [f stringFromNumber:@([number longLongValue])]?:@"0";}
void BarvikhaDrawPause(CGContextRef context,CGRect bounds,NSDictionary *state){
    static UIImage *background,*portrait;
    if(!background)background=[UIImage imageWithContentsOfFile:[NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"HUD/pause_background.png"]];
    if(!portrait)portrait=[UIImage imageWithContentsOfFile:[NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"HUD/pause_portrait.png"]];
    [background drawInRect:bounds];
    CGFloat s=bounds.size.height/720.0,x=(bounds.size.width-1280*s)/2;
    CGContextSaveGState(context);CGContextTranslateCTM(context,x,0);CGContextScaleCTM(context,s,s);
    NSString *page=[state[@"page"] isKindOfClass:NSString.class]?state[@"page"]:@"main";
    Label(@"Пауза  Ⅱ",PR(1110,35,155,40),26,YES,nil);
    NSArray *titles=@[@"Продолжить",@"Карта",@"Настройки",@"Статистика",@"Справка",@"Выход из игры"];
    NSArray *symbols=@[@"play.fill",@"map",@"gearshape",@"chart.bar.fill",@"questionmark.circle",@"rectangle.portrait.and.arrow.right"];
    NSArray *pages=@[@"main",@"map",@"settings",@"stats",@"help",@"exit"];
    for(NSUInteger i=0;i<titles.count;i++){
        CGRect r=PR(128,153+i*75,400,63);Panel(r,18,[page isEqual:pages[i]]);Symbol(symbols[i],PR(157,r.origin.y+18,29,29));Label(titles[i],PR(226,r.origin.y+16,295,43),24,YES,nil);
    }
    Panel(PR(575,164,580,340),30,NO);
    if([page isEqual:@"main"]){
        [portrait drawInRect:PR(588,182,252,322)];
        NSString *nickname=[state[@"nickname"] isKindOfClass:NSString.class]?state[@"nickname"]:@"Игрок";
        Label(nickname,PR(852,199,282,42),28,YES,nil);
        NSInteger pid=[state[@"id"] integerValue],score=[state[@"score"] integerValue];
        Label(pid>=0?[NSString stringWithFormat:@"ID: %ld",(long)pid]:@"Автономный режим",PR(853,240,273,28),17,NO,[UIColor colorWithWhite:0.8 alpha:1]);
        Label(@"Уровень: —",PR(853,284,170,28),18,YES,nil);
        Label(score>=0?[NSString stringWithFormat:@"Очки: %ld",(long)score]:@"EXP: —",PR(1024,286,113,25),15,NO,[UIColor colorWithWhite:0.8 alpha:1]);
        Panel(PR(853,314,270,11),5,NO);
        NSArray *names=@[@"wallet.bifold",@"building.columns",@"crown"];
        NSArray *values=@[[NSString stringWithFormat:@"₽ %@",Cash(state[@"money"])],@"Банк: —",@"Премиум: —"];
        for(NSUInteger i=0;i<3;i++){CGFloat y=352+i*51;Symbol(names[i],PR(866,y,24,24));Label(values[i],PR(913,y-1,220,35),19,YES,nil);}
    }else if([page isEqual:@"settings"]){
        Label(@"Настройки интерфейса",PR(602,186,520,40),25,YES,nil);
        NSArray *names=@[@"Показывать FPS / PING",@"Сообщения сервера"];
        for(NSUInteger i=0;i<2;i++){
            CGFloat y=247+i*74;Panel(PR(602,y,523,58),12,NO);Label(names[i],PR(620,y+15,390,35),20,YES,nil);
            Label([state[i==0?@"showMetrics":@"showChat"] boolValue]?@"ВКЛ":@"ВЫКЛ",PR(1040,y+16,80,30),17,YES,Gold());
        }
        if([state[@"offline"] boolValue]){
            Panel(PR(602,410,250,52),12,NO);Label(@"Тест Bugatti Divo",PR(616,425,234,30),17,YES,nil);
            Panel(PR(866,410,259,52),12,NO);Label(@"Тест скина",PR(884,425,234,30),17,YES,nil);
        }
    }else{
        NSString *title=@"Статистика",*body=@"";
        if([page isEqual:@"stats"]){
            body=[NSString stringWithFormat:@"Здоровье: %@%%     Броня: %@%%\nДеньги: ₽ %@\nСервер: %@\n%@",state[@"health"]?:@0,state[@"armour"]?:@0,Cash(state[@"money"]),state[@"server"]?:@"—",state[@"status"]?:@""];
        }else if([page isEqual:@"help"]){
            title=@"Справка";body=@"Миникарта открывает паузу. Кнопка «Карта» — полный атлас.\n\nВ онлайне мир продолжает работать. Окна входа и регистрации присылает сервер.\n\nНаш тестовый сервер: /help, /stats, /pos, /car.\nОтчёт подключения сохраняется в диагностике лаунчера.";
        }else if([page isEqual:@"exit"]){
            title=@"Выйти из игры?";body=@"Клиент завершит игровой сеанс и вернётся в лаунчер.";
            Panel(PR(602,388,250,59),14,YES);Label(@"Выйти",PR(673,405,150,35),22,YES,nil);
            Panel(PR(875,388,250,59),14,NO);Label(@"Отмена",PR(943,405,170,35),22,YES,nil);
        }
        Label(title,PR(602,190,520,43),27,YES,nil);
        NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];style.lineSpacing=7;
        [body drawInRect:PR(602,247,523,[page isEqual:@"exit"]?115:235) withAttributes:@{NSFontAttributeName:[UIFont systemFontOfSize:18],NSForegroundColorAttributeName:UIColor.whiteColor,NSParagraphStyleAttributeName:style}];
    }
    CGContextRestoreGState(context);
}
