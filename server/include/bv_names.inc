// UTF-8 source, compiled as Windows-1251. Stable SA-MP login + RP display name.
#define BV_NAME_MENU (1400)
#define BV_NAME_EDIT (1401)
#define BV_NAME_TAB (1402)
new gNameLatin[MAX_PLAYERS][25],gNameRussian[MAX_PLAYERS][25];
new bool:gNameEnabled[MAX_PLAYERS],bool:gNameReady[MAX_PLAYERS],gNameTabNext[MAX_PLAYERS];

stock BVName_Lower(value)
{
    if(value>='A' && value<='Z' || value>=192 && value<=223)return value+32;
    if(value==168)return 184;return value;
}
stock BVName_Upper(value)
{
    if(value>=224 && value<=255)return value-32;
    if(value==184)return 168;return value;
}
stock bool:BVName_Equal(const a[],const b[])
{
    if(strlen(a)!=strlen(b))return false;
    for(new i=0;a[i]!=0;i++)if(BVName_Lower(a[i])!=BVName_Lower(b[i]))return false;
    return true;
}
stock bool:BVName_Symbol(c)
{
    return c=='_' || c=='[' || c==']' || c=='(' || c==')' || c=='$' || c=='@' || c=='.' || c=='=';
}
stock bool:BVName_Valid(const name[])
{
    new n=strlen(name);if(n<3 || n>24)return false;
    for(new i=0;i<n;i++)
    {
        new c=name[i];
        if(c>='A' && c<='Z' || c>='a' && c<='z' || c>='0' && c<='9' || c>=192 && c<=255 || c==168 || c==184)continue;
        if(!BVName_Symbol(c))return false;
    }
    return true;
}
stock BVName_GetDisplay(playerid,dest[],size)
{
    if(!gNameReady[playerid])return GetPlayerName(playerid,dest,size);
    format(dest,size,"%s",gNameEnabled[playerid] ? gNameRussian[playerid]:gNameLatin[playerid]);return strlen(dest);
}
stock bool:BVName_Available(playerid,const candidate[])
{
    new current[25];
    for(new id=0;id<MAX_PLAYERS;id++)
    {
        if(id==playerid || !IsPlayerConnected(id) || !gNameReady[id])continue;
        BVName_GetDisplay(id,current,sizeof current);
        if(BVName_Equal(current,candidate) || BVName_Equal(gNameLatin[id],candidate))return false;
    }
    return true;
}
stock bool:BVName_Auto(const latin[],dest[],size)
{
    static const single[][]={"а","б","к","д","е","ф","г","х","и","ж","к","л","м","н","о","п","к","р","с","т","у","в","в","кс","й","з"};
    static const pairs[][]={"shch","sch","yo","yu","ya","zh","kh","ch","sh","ts","ye"};
    static const mapped[][]={"щ","щ","ё","ю","я","ж","х","ч","ш","ц","е"};
    // Common alternate Latin spellings cannot be recovered from letters alone.
    static const common[][]={"anatoly","anatolii","dmitry","dmitri","alexey","aleksei","sergey","sergei","sergej","andrei","ilya","ilyia"};
    static const known[][]={"Анатолий","Анатолий","Дмитрий","Дмитрий","Алексей","Алексей","Сергей","Сергей","Сергей","Андрей","Илья","Илья"};
    dest[0]=0;new i=0;
    while(latin[i]!=0)
    {
        new end=i;while(latin[end]!=0 && latin[end]!='_')end++;
        new token[25],bool:found=false;strmid(token,latin,i,end,sizeof token);
        for(new k=0;k<sizeof common;k++)if((i==0 || latin[i-1]=='_') && !strcmp(token,common[k],true))
        {
            if(strlen(dest)+strlen(known[k])>=size)return false;
            strcat(dest,known[k],size);i=end;found=true;break;
        }
        if(found)
        {
            if(latin[i]=='_')
            {
                if(strlen(dest)+1>=size)return false;
                strcat(dest,"_",size);i++;
            }
            continue;
        }
        new out[5],take=1;out[0]=0;
        for(new k=0;k<sizeof pairs;k++)if(!strcmp(latin[i],pairs[k],true,strlen(pairs[k])))
        {format(out,sizeof out,"%s",mapped[k]);take=strlen(pairs[k]);break;}
        if(out[0]==0)
        {
            new lower=BVName_Lower(latin[i]);
            if(lower>='a' && lower<='z')format(out,sizeof out,"%s",single[lower-'a']);
            else {out[0]=latin[i];out[1]=0;}
        }
        if(latin[i]>='A' && latin[i]<='Z')out[0]=BVName_Upper(out[0]);
        if(strlen(dest)+strlen(out)>=size)return false;strcat(dest,out,size);i+=take;
    }
    return BVName_Valid(dest);
}
stock BVName_Path(playerid,path[],size)
{
    format(path,size,"bv_names/");new hex[3];
    for(new i=0;gNameLatin[playerid][i]!=0;i++)
    {format(hex,sizeof hex,"%02x",BVName_Lower(gNameLatin[playerid][i]));strcat(path,hex,size);}
    strcat(path,".ini",size);
}
stock bool:BVName_Save(playerid)
{
    new path[80],data[80];BVName_Path(playerid,path,sizeof path);
    new File:file=fopen(path,io_write);if(!file)return false;
    format(data,sizeof data,"BVNAME1\n%d\n%s\n",gNameEnabled[playerid] ? 1:0,gNameRussian[playerid]);
    fwrite(file,data);fclose(file);return true;
}
stock BVName_TrimLine(line[])
{
    new n=strlen(line);while(n>0 && (line[n-1]=='\n' || line[n-1]=='\r'))line[--n]=0;
}
stock BVName_Init(playerid)
{
    gNameReady[playerid]=false;gNameTabNext[playerid]=0;GetPlayerName(playerid,gNameLatin[playerid],25);
    gNameEnabled[playerid]=BVName_Auto(gNameLatin[playerid],gNameRussian[playerid],25);
    if(!gNameEnabled[playerid])gNameRussian[playerid][0]=0;
    new path[80],line[80],candidate[80],mode[8];BVName_Path(playerid,path,sizeof path);
    if(fexist(path))
    {
        new File:file=fopen(path,io_read);
        if(file)
        {
            fread(file,line,sizeof line);fread(file,mode,sizeof mode);fread(file,candidate,sizeof candidate);fclose(file);
            BVName_TrimLine(line);BVName_TrimLine(mode);BVName_TrimLine(candidate);
            if(!strcmp(line,"BVNAME1") && (!strcmp(mode,"0") || !strcmp(mode,"1")) && BVName_Valid(candidate))
            {format(gNameRussian[playerid],25,"%s",candidate);gNameEnabled[playerid]=mode[0]=='1';}
        }
    }
    if(gNameEnabled[playerid] && !BVName_Available(playerid,gNameRussian[playerid]))gNameEnabled[playerid]=false;
    gNameReady[playerid]=true;
}
stock BVName_SendTo(playerid,target)
{
    new line[100];format(line,sizeof line,"~BVN1~N|%d|%d|%s|%s",playerid,gNameEnabled[playerid] ? 1:0,gNameLatin[playerid],gNameRussian[playerid]);
    SendClientMessage(target,0x000000FF,line);
}
stock BVName_Publish(playerid)
{
    for(new target=0;target<MAX_PLAYERS;target++)if(IsPlayerConnected(target) && gEntered[target])BVName_SendTo(playerid,target);
}
stock BVName_SyncFor(playerid)
{
    for(new id=0;id<MAX_PLAYERS;id++)if(IsPlayerConnected(id) && gNameReady[id])BVName_SendTo(id,playerid);
    BVName_Publish(playerid);
}
stock BVName_Disconnect(playerid)
{
    new line[32];format(line,sizeof line,"~BVN1~D|%d",playerid);gNameReady[playerid]=false;
    for(new target=0;target<MAX_PLAYERS;target++)if(target!=playerid && IsPlayerConnected(target) && gEntered[target])SendClientMessage(target,0x000000FF,line);
    gNameLatin[playerid][0]=0;gNameRussian[playerid][0]=0;gNameEnabled[playerid]=false;
}
stock bool:BVName_Set(playerid,const russian[],bool:enabled)
{
    if(!BVName_Valid(russian)){SendClientMessage(playerid,COLOR_INFO,"Имя: 3–24 буквы/цифры, разделитель _. Без пробелов и цветовых кодов.");return false;}
    if(!BVName_Available(playerid,russian)){SendClientMessage(playerid,COLOR_INFO,"Это имя уже используется другим игроком.");return false;}
    new copy[25];format(copy,sizeof copy,"%s",russian);
    format(gNameRussian[playerid],25,"%s",copy);gNameEnabled[playerid]=enabled;
    if(!BVName_Save(playerid))SendClientMessage(playerid,COLOR_INFO,"Имя применено, но не сохранено. Создайте scriptfiles/bv_names на сервере.");
    BVName_Publish(playerid);return true;
}
stock BVName_Menu(playerid)
{
    new body[180];format(body,sizeof body,"Русский ник: %s\nИзменить русский вариант\nВосстановить автотранслит",gNameEnabled[playerid] ? "включён":"выключен");
    ShowPlayerDialog(playerid,BV_NAME_MENU,DIALOG_STYLE_LIST,"Имя персонажа",body,"Выбрать","Закрыть");
}
// The one resolver for future RP commands: exact ID, login or active display
// name. Ambiguous/partial matches never silently choose a player.
stock BVName_FindPlayer(const text[])
{
    if(text[0]==0)return INVALID_PLAYER_ID;
    new bool:numeric=true;
    for(new i=0;text[i]!=0;i++)if(text[i]<'0' || text[i]>'9'){numeric=false;break;}
    if(numeric)
    {
        if(strlen(text)>4)return INVALID_PLAYER_ID;new id=strval(text);
        return id>=0 && id<MAX_PLAYERS && IsPlayerConnected(id) && gEntered[id] ? id:INVALID_PLAYER_ID;
    }
    new found=INVALID_PLAYER_ID,name[25];
    for(new id=0;id<MAX_PLAYERS;id++)if(IsPlayerConnected(id) && gEntered[id] && gNameReady[id])
    {
        BVName_GetDisplay(id,name,sizeof name);
        if(BVName_Equal(text,gNameLatin[id]) || BVName_Equal(text,name))
        {if(found!=INVALID_PLAYER_ID)return INVALID_PLAYER_ID;found=id;}
    }
    return found;
}
stock BVName_Tab(playerid,start=0)
{
    new body[1800]="ID\tИмя\tУровень\tПинг\n",row[80],name[25],shown=0,id=start;
    for(;id<MAX_PLAYERS;id++)if(IsPlayerConnected(id) && gEntered[id])
    {
        if(shown==20)break;BVName_GetDisplay(id,name,sizeof name);
        format(row,sizeof row,"%d\t%s\t%d\t%d\n",id,name,GetPlayerScore(id),GetPlayerPing(id));strcat(body,row,sizeof body);shown++;
    }
    gNameTabNext[playerid]=id<MAX_PLAYERS ? id:0;
    ShowPlayerDialog(playerid,BV_NAME_TAB,DIALOG_STYLE_TABLIST_HEADERS,"Игроки на сервере",body,gNameTabNext[playerid]>0 ? "Далее":"Обновить","Закрыть");
}
stock BVName_Dialog(playerid,dialogid,response,listitem,const inputtext[])
{
    if(dialogid==BV_NAME_TAB){if(response)BVName_Tab(playerid,gNameTabNext[playerid]);return 1;}
    if(dialogid==BV_NAME_EDIT){if(response)BVName_Set(playerid,inputtext,gNameEnabled[playerid]);if(response)BVName_Menu(playerid);return 1;}
    if(dialogid!=BV_NAME_MENU)return 0;if(!response)return 1;
    if(listitem==0)
    {
        if(!gNameRussian[playerid][0])SendClientMessage(playerid,COLOR_INFO,"Сначала задайте корректный русский вариант имени.");
        else BVName_Set(playerid,gNameRussian[playerid],!gNameEnabled[playerid]);BVName_Menu(playerid);
    }
    else if(listitem==1)
    {
        new body[180];format(body,sizeof body,"Логин: %s\nРусский вариант: %s\nВведите исправленное имя (3–24 символа):",gNameLatin[playerid],gNameRussian[playerid]);
        ShowPlayerDialog(playerid,BV_NAME_EDIT,DIALOG_STYLE_INPUT,"Изменить имя персонажа",body,"Сохранить","Назад");
    }
    else if(listitem==2)
    {
        new automatic[25];if(BVName_Auto(gNameLatin[playerid],automatic,sizeof automatic))BVName_Set(playerid,automatic,gNameEnabled[playerid]);
        else SendClientMessage(playerid,COLOR_INFO,"Автотранслит не помещается в 24 символа. Задайте имя вручную.");BVName_Menu(playerid);
    }
    return 1;
}
stock BVName_Command(playerid,const cmd[])
{
    if(!strcmp(cmd,"/nick",true) || !strcmp(cmd,"/name",true)){BVName_Menu(playerid);return 1;}
    if(!strcmp(cmd,"/tab",true)){BVName_Tab(playerid);return 1;}
    if(!strcmp(cmd,"/id ",true,4))
    {
        new id=BVName_FindPlayer(cmd[4]),line[100],name[25];
        if(id==INVALID_PLAYER_ID)SendClientMessage(playerid,COLOR_INFO,"Игрок не найден. Укажите точный ник или ID.");
        else
        {
            BVName_GetDisplay(id,name,sizeof name);
            format(line,sizeof line,"%s — ID %d (логин %s)",name,id,gNameLatin[id]);
            SendClientMessage(playerid,COLOR_INFO,line);
        }
        return 1;
    }
    return 0;
}
