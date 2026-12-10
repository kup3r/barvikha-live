package com.barvikha.revival;

import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.text.TextUtils;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.*;
import org.json.*;
import java.util.*;

/** The original 16:9 launcher composition, scaled as a whole without cropping controls. */
public final class OriginalLauncherLayout extends FrameLayout {
    public interface Actions {
        void select(int index); void play(); void settings(); void news(int index); void shop(); void refresh();
        void install(); void cancel(); void verify(); void external(); void message(String title,String body);
    }
    private final FrameLayout stage;
    private final JSONObject config;
    private final Actions actions;
    private final Typeface bold, light;
    private final String[] words = {"one","two","three","four","five","six","seven","eight","nine"};
    private final Map<String, int[]> stats = new HashMap<>();
    private final TextView total, serverName, serverOnline, footer;
    private final ImageView selectedIcon;
    private final EditText nickname;
    private final View[] selectedLines = new View[9];
    private FrameLayout overlay;
    private final android.content.SharedPreferences prefs;
    private ImageView playImage;
    private View downloadTrack, downloadFill;
    private TextView downloadCaption, fileStatus;
    private boolean cacheInstalled,cacheBusy;
    private float cacheProgress;
    private String cacheText="Полный кэш ещё не установлен";
    private int selected;

    public OriginalLauncherLayout(Context context, JSONObject data, String nick, int selectedIndex, Actions callbacks) {
        super(context); prefs=context.getSharedPreferences("launcher",Context.MODE_PRIVATE); config=data; actions=callbacks; selected=selectedIndex;
        bold=Typeface.createFromAsset(context.getAssets(), "fonts/ttnorms_bold.ttf");
        light=Typeface.createFromAsset(context.getAssets(), "fonts/ttnorms_extralight.ttf");
        setBackground(new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,new int[]{0xff191e22,0xff270a04}));
        stage=new FrameLayout(context); addView(stage,new FrameLayout.LayoutParams(960,540));
        image(stage,"background_left_part",0,0,480,540,null);
        image(stage,"background_right_part",480,0,480,540,null);
        View rail=new View(context); rail.setBackground(new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,new int[]{0xff201515,0xff0f0e0e}));
        place(stage,rail,0,0,60,540);
        image(stage,"total_online",7,11,47,25,actions::refresh);
        total=text(stage,"—",14,0xffff4f26,0,35,60,20,false,Gravity.CENTER); total.setRotation(-8);
        for(int i=0;i<9;i++) {
            final int index=i; int y=60+i*53;
            View line=new View(context); line.setBackgroundColor(0xffffb400); place(stage,line,0,y,3,53); selectedLines[i]=line;
            image(stage,"server_icon_"+words[i],11,y+5,38,43,()->{ actions.select(index); showServers(); });
            View divider=new View(context);divider.setBackgroundColor(0x222d2d2d);place(stage,divider,3,y+52,57,1);
        }
        TextView nickLabel=text(stage,"Никнейм:",10,0xff939393,92,18,46,22,false,Gravity.CENTER_VERTICAL);
        nickname=new EditText(context); nickname.setText(nick);nickname.setHint("Name_Surname");nickname.setSingleLine(true);
        nickname.setTextSize(TypedValue.COMPLEX_UNIT_PX,12);nickname.setTextColor(Color.WHITE);nickname.setHintTextColor(0xff737373);
        nickname.setTypeface(bold);nickname.setPadding(4,0,4,0);nickname.setBackgroundColor(Color.TRANSPARENT);
        nickname.setImeOptions(EditorInfo.IME_FLAG_NO_EXTRACT_UI|EditorInfo.IME_ACTION_DONE);
        nickname.setInputType(android.text.InputType.TYPE_CLASS_TEXT|android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        nickname.setFilters(new android.text.InputFilter[]{new android.text.InputFilter.LengthFilter(24)});
        View nickBorder=new View(context);GradientDrawable border=new GradientDrawable();border.setColor(Color.TRANSPARENT);border.setStroke(1,0xff2c3339);nickBorder.setBackground(border);
        place(stage,nickBorder,88,15,155,28);place(stage,nickname,137,17,102,24);
        image(stage,"ic_settings_enabled",913,13,40,40,actions::settings);
        selectedIcon=image(stage,"server_icon_"+words[selected],105,169,38,44,this::showServers);
        selectedIcon.setContentDescription("Выбор сервера");
        serverName=text(stage,"",14,Color.WHITE,149,174,230,42,true,Gravity.CENTER_VERTICAL);
        serverName.setOnClickListener(v->showServers());
        image(stage,"online",485,164,79,22,actions::refresh);
        serverOnline=text(stage,"—",20,0xffff4f26,490,184,70,28,false,Gravity.CENTER); serverOnline.setRotation(-8);
        image(stage,"original_news_0",105,218,476,268,()->actions.news(0));
        playImage=image(stage,"play_button_enabled",247,478,175,66,actions::play);playImage.setContentDescription("Играть");
        image(stage,"last_news",582,52,257,111,null);
        image(stage,"original_news_1",585,164,250,141,()->actions.news(1));
        image(stage,"original_news_2",585,315,250,141,()->actions.news(2));
        TextView more=text(stage,"ЕЩЁ НОВОСТИ",11,Color.WHITE,654,456,114,29,false,Gravity.CENTER);
        GradientDrawable moreBackground=new GradientDrawable();moreBackground.setColor(0x775c4944);moreBackground.setCornerRadii(new float[]{0,0,0,0,12,12,12,12});more.setBackground(moreBackground);
        more.setOnClickListener(v->actions.news(-1));
        image(stage,"donate_enabled",924,204,36,130,actions::shop);
        image(stage,"logo",904,475,56,56,null);
        footer=text(stage,"Внешний ReSA · тест совместимости",7,0xffa28d83,75,528,800,10,false,Gravity.CENTER);
        downloadTrack=new View(context);downloadTrack.setBackgroundColor(0x55555555);place(stage,downloadTrack,60,535,900,5);
        downloadFill=new View(context);downloadFill.setBackground(new GradientDrawable(GradientDrawable.Orientation.LEFT_RIGHT,new int[]{0xffffd600,0xffff8600,0xffed452b}));place(stage,downloadFill,60,535,1,5);
        downloadCaption=text(stage,"",12,Color.WHITE,80,514,850,20,false,Gravity.CENTER_VERTICAL);
        setCacheState(false,false,0,"Полный кэш ещё не установлен · встроенный клиент не подключён");
        setSelected(selected);
    }

    private int resource(String name) { return getResources().getIdentifier(name,"drawable",getContext().getPackageName()); }
    private ImageView image(FrameLayout parent,String name,int x,int y,int w,int h,Runnable click) {
        ImageView image=new ImageView(getContext()); image.setImageResource(resource(name));
        image.setScaleType(name.startsWith("original_news") ? ImageView.ScaleType.CENTER_CROP : ImageView.ScaleType.FIT_XY);
        if(name.startsWith("original_news")) { GradientDrawable shape=new GradientDrawable();shape.setCornerRadius(5);shape.setColor(Color.BLACK);image.setBackground(shape);image.setClipToOutline(true); }
        if(click!=null){image.setOnClickListener(v->click.run());image.setContentDescription(name);}
        place(parent,image,x,y,w,h);return image;
    }
    private TextView text(FrameLayout parent,String value,int size,int color,int x,int y,int w,int h,boolean strong,int gravity) {
        TextView view=new TextView(getContext());view.setText(value);view.setTextSize(TypedValue.COMPLEX_UNIT_PX,size);view.setTextColor(color);
        view.setTypeface(strong?bold:light);view.setGravity(gravity);view.setIncludeFontPadding(false);
        place(parent,view,x,y,w,h);return view;
    }
    private void place(FrameLayout parent,View view,int x,int y,int w,int h) { FrameLayout.LayoutParams p=new FrameLayout.LayoutParams(w,h);p.leftMargin=x;p.topMargin=y;parent.addView(view,p); }
    @Override protected void onSizeChanged(int w,int h,int oldW,int oldH) {
        super.onSizeChanged(w,h,oldW,oldH);float scale=Math.min(w/960f,h/540f);
        stage.setPivotX(0);stage.setPivotY(0);stage.setScaleX(scale);stage.setScaleY(scale);
        stage.setTranslationX((w-960*scale)/2);stage.setTranslationY((h-540*scale)/2);
    }
    public EditText nicknameEditor(){return nickname;}
    public void setStatus(String value){footer.setText(value);}
    public void setSelected(int index) {
        selected=index;for(int i=0;i<9;i++)selectedLines[i].setVisibility(i==index?VISIBLE:INVISIBLE);
        JSONObject s=config.optJSONArray("servers").optJSONObject(index);
        serverName.setText("БАРВИХА\n"+s.optString("name").toUpperCase(new Locale("ru")));
        selectedIcon.setImageResource(resource("server_icon_"+words[index]));updateNumbers();
    }
    private String address(int index){JSONObject s=config.optJSONArray("servers").optJSONObject(index);return s.optString("host")+":"+s.optInt("port");}
    private void updateNumbers(){int[] row=stats.get(address(selected));serverOnline.setText(row==null?"—":String.valueOf(row[0]));int sum=0;for(int[] r:stats.values())sum+=r[0];total.setText(stats.isEmpty()?"—":String.valueOf(sum));}
    public void setServerStats(JSONArray remote){stats.clear();for(int i=0;i<remote.length();i++){JSONObject s=remote.optJSONObject(i);if(s!=null)stats.put(s.optString("address"),new int[]{s.optInt("players"),s.optInt("maxplayers",850)});}updateNumbers();}
    public void showServers(){
        hideServers();
        overlay=new FrameLayout(getContext());overlay.setBackgroundColor(0xb8000000);place(stage,overlay,0,0,960,540);
        overlay.setOnClickListener(v->hideServers());
        image(overlay,"background_donate",230,122,500,296,()->{});
        for(int i=0;i<9;i++) {
            final int index=i;int x=260+(i%5)*91,y=180+(i/5)*104;
            FrameLayout card=new FrameLayout(getContext());place(overlay,card,x,y,77,77);
            String bg="server_background_"+words[i]+"_enabled";
            card.setBackgroundResource(resource(i==8?"server_background_five_enabled":bg));
            image(card,"server_icon_"+words[i],25,11,27,29,null);
            JSONObject s=config.optJSONArray("servers").optJSONObject(i);
            text(card,s.optString("name").toUpperCase(new Locale("ru")),7,Color.WHITE,1,45,75,10,true,Gravity.CENTER);
            int[] count=stats.get(address(i));
            text(card,(count==null?"—":String.valueOf(count[0]))+" / "+(count==null?850:count[1]),10,Color.WHITE,0,56,77,14,false,Gravity.CENTER);
            card.setContentDescription("Сервер "+(i+1)+" "+s.optString("name"));card.setOnClickListener(v->{actions.select(index);hideServers();});
        }
        image(overlay,"close_enabled",700,135,16,16,this::hideServers).setContentDescription("Закрыть выбор сервера");
    }
    public void hideServers(){if(overlay!=null){stage.removeView(overlay);overlay=null;}fileStatus=null;}

    private FrameLayout panel(String background,int x,int y,int w,int h,Runnable close){
        hideServers();overlay=new FrameLayout(getContext());overlay.setBackgroundColor(0xb8000000);place(stage,overlay,0,0,960,540);overlay.setOnClickListener(v->close.run());
        FrameLayout box=new FrameLayout(getContext());place(overlay,box,x,y,w,h);box.setBackgroundResource(resource(background));box.setOnClickListener(v->{});return box;
    }
    private TextView caption(FrameLayout parent,String value,int x,int y,int w,int h){return text(parent,value,16,0xffcccccc,x,y,w,h,false,Gravity.CENTER_VERTICAL);}
    private TextView command(FrameLayout parent,String label,int x,int y,int w,int h,Runnable action){
        TextView button=text(parent,label,16,Color.BLACK,x,y,w,h,true,Gravity.CENTER);
        GradientDrawable bg=new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,new int[]{0xffffd02e,0xffffa824});bg.setCornerRadius(7);button.setBackground(bg);button.setOnClickListener(v->action.run());button.setContentDescription(label);return button;
    }
    private EditText edit(FrameLayout parent,String value,String hint,int x,int y,int w,int h){
        EditText view=new EditText(getContext());view.setSingleLine();view.setText(value);view.setHint(hint);view.setTextColor(Color.WHITE);view.setHintTextColor(0xff999999);view.setTypeface(bold);view.setTextSize(TypedValue.COMPLEX_UNIT_PX,17);view.setPadding(4,0,4,0);view.setBackgroundColor(Color.TRANSPARENT);view.setImeOptions(EditorInfo.IME_FLAG_NO_EXTRACT_UI|EditorInfo.IME_ACTION_DONE);place(parent,view,x,y,w,h);return view;
    }
    public void showSettings(){showSettings(false);}
    private void showSettings(boolean graphics){
        FrameLayout box=panel("background_settings",155,78,650,384,this::hideServers);
        image(box,graphics?"client_disabled":"client_enabled",0,0,325,61,()->showSettings(false)).setContentDescription("Вкладка Клиент");
        image(box,graphics?"graphics_enabled":"graphics_disabled",325,0,325,61,()->showSettings(true)).setContentDescription("Вкладка Графика");
        image(box,"close_enabled",626,8,16,16,this::hideServers).setContentDescription("Закрыть настройки");
        if(!graphics){
            text(box,"Никнейм",13,0xffaaaaaa,35,70,225,18,false,Gravity.CENTER);
            EditText name=edit(box,nickname.getText().toString(),"Name_Surname",35,89,220,29);name.setGravity(Gravity.CENTER);name.setContentDescription("Никнейм в настройках");
            name.addTextChangedListener(new android.text.TextWatcher(){public void beforeTextChanged(CharSequence s,int st,int c,int a){}public void onTextChanged(CharSequence s,int st,int b,int c){nickname.setText(s);prefs.edit().putString("nickname",s.toString()).apply();}public void afterTextChanged(android.text.Editable e){}});
            image(box,"edit_enabled",266,81,22,20,()->{name.requestFocus();((android.view.inputmethod.InputMethodManager)getContext().getSystemService(Context.INPUT_METHOD_SERVICE)).showSoftInput(name,android.view.inputmethod.InputMethodManager.SHOW_IMPLICIT);});
            caption(box,"Ваше игровое имя",330,73,285,44);
            TextView server=text(box,"Барвиха "+config.optJSONArray("servers").optJSONObject(selected).optString("name")+"  ▾",17,Color.WHITE,30,124,270,36,false,Gravity.CENTER);server.setOnClickListener(v->showServers());
            caption(box,"Выбор сервера",330,124,285,36);
            image(box,"reinstall_game_enabled",30,172,270,48,()->{hideServers();showFiles();}).setContentDescription("Переустановить игру");
            caption(box,"Полный кэш, карта и модели игры",330,172,285,48);
            image(box,"reset_settings_enabled",30,227,270,48,()->actions.message("Сброс настроек","Для сброса нажми кнопку подтверждения в настройках графики.")).setContentDescription("Сбросить настройки");
            // Reset only launcher game preferences; installed data and nickname are retained.
            box.getChildAt(box.getChildCount()-1).setOnClickListener(v->new android.app.AlertDialog.Builder(getContext()).setTitle("Сбросить настройки игры?").setMessage("FPS, строки чата и шрифт вернутся к исходным значениям. Файлы сохранятся.").setPositiveButton("Сбросить",(d,which)->{prefs.edit().putInt("fps",60).putInt("chatLines",8).putBoolean("boldGameFont",false).apply();showSettings(false);}).setNegativeButton("Отмена",null).show());
            caption(box,"Вернуть FPS, чат и шрифт к исходным значениям",330,227,285,48);
            text(box,"УВЕДОМЛЕНИЯ",16,Color.WHITE,30,291,195,36,true,Gravity.CENTER_VERTICAL);
            toggle(box,false,false,238,298,()->{}).setContentDescription("Уведомления недоступны");
            caption(box,"Push-сервис ещё не подключён",330,290,285,44);
        }else{
            text(box,"FPS",17,Color.WHITE,30,84,60,46,true,Gravity.CENTER_VERTICAL);choices(box,new int[]{30,60,90},"fps",60,"FPS",95,89);
            caption(box,"Ограничение кадров в игре",330,84,285,46);
            text(box,"ЧАТ",17,Color.WHITE,30,137,60,46,true,Gravity.CENTER_VERTICAL);choices(box,new int[]{8,12,16},"chatLines",8,"Строк чата",95,142);
            caption(box,"Количество строк в чате",330,137,285,46);
            image(box,"extra_materials_enabled",30,199,270,48,this::showFiles).setContentDescription("Улучшенная графика");caption(box,"Дополнительные материалы входят в полный кэш",330,199,285,48);
            text(box,"ЖИРНЫЙ ШРИФТ",16,Color.WHITE,30,260,218,46,true,Gravity.CENTER_VERTICAL);
            toggle(box,prefs.getBoolean("boldGameFont",false),true,249,268,()->{prefs.edit().putBoolean("boldGameFont",!prefs.getBoolean("boldGameFont",false)).apply();showSettings(true);}).setContentDescription("Жирный шрифт");
            caption(box,"Стиль шрифта в игре",330,260,285,46);
        }
        text(box,"Параметры игры сохраняются. Встроенный движок пока не подключён.",12,0xffbbbbbb,30,345,590,27,false,Gravity.CENTER_VERTICAL);
    }
    private void choices(FrameLayout parent,int[] values,String key,int fallback,String prefix,int x,int y){
        for(int i=0;i<values.length;i++){final int value=values[i];TextView choice=text(parent,String.valueOf(value),18,Color.WHITE,x+i*49,y,47,31,false,Gravity.CENTER);choice.setSelected(prefs.getInt(key,fallback)==value);if(choice.isSelected()){GradientDrawable bg=new GradientDrawable();bg.setColor(0x99ed7a0a);bg.setStroke(1,0xffff901c);choice.setBackground(bg);}choice.setContentDescription(prefix+" "+value);choice.setOnClickListener(v->{prefs.edit().putInt(key,value).apply();showSettings(true);});}
    }
    private View toggle(FrameLayout parent,boolean checked,boolean enabled,int x,int y,Runnable action){
        FrameLayout track=new FrameLayout(getContext());GradientDrawable bg=new GradientDrawable();bg.setColor(checked?0xffbf641e:0xff706865);bg.setCornerRadius(14);track.setBackground(bg);place(parent,track,x,y,50,28);
        View thumb=new View(getContext());GradientDrawable circle=new GradientDrawable();circle.setColor(Color.WHITE);circle.setShape(GradientDrawable.OVAL);thumb.setBackground(circle);place(track,thumb,checked?24:2,2,24,24);
        track.setEnabled(enabled);track.setAlpha(enabled?1f:0.45f);track.setSelected(checked);track.setOnClickListener(v->action.run());
        track.setAccessibilityDelegate(new View.AccessibilityDelegate(){@Override public void onInitializeAccessibilityNodeInfo(View host,android.view.accessibility.AccessibilityNodeInfo info){super.onInitializeAccessibilityNodeInfo(host,info);info.setClassName("android.widget.Switch");info.setCheckable(true);info.setChecked(checked);}});return track;
    }
    public void showStore(){
        FrameLayout box=panel("donate_background",140,70,680,400,this::hideServers);
        image(box,"close_enabled",642,18,20,20,this::hideServers).setContentDescription("Закрыть магазин");
        TextView title=text(box,"ПОПОЛНИТЬ\nСЧЁТ",29,Color.WHITE,35,30,180,95,true,Gravity.CENTER);title.setRotation(-7);
        TextView server=text(box,config.optJSONArray("servers").optJSONObject(selected).optString("name")+"  ▾",17,Color.WHITE,272,24,245,32,false,Gravity.CENTER);server.setOnClickListener(v->showServers());
        edit(box,nickname.getText().toString(),"Введите никнейм",277,65,235,32);
        text(box,"Сумма:",18,Color.WHITE,302,101,90,32,false,Gravity.CENTER_VERTICAL);
        EditText amount=edit(box,"","0",397,101,95,32);amount.setInputType(android.text.InputType.TYPE_CLASS_NUMBER);
        image(box,"pay_enabled",323,136,142,42,()->actions.message("Оплата недоступна","Оплата не подключена к возрождённому проекту. Деньги не списываются.")).setContentDescription("К оплате");
        text(box,"ОПЛАТА ПОКА НЕДОСТУПНА",11,0xffffa329,240,180,310,20,true,Gravity.CENTER);
        text(box,"ЧТО МОЖНО КУПИТЬ?",18,Color.WHITE,130,207,420,24,true,Gravity.CENTER);
        image(box,"price",80,232,520,164,null);
    }
    public void showNews(int index){if(index<0){showNewsGrid();return;}showArticle(index,false);}
    private void showNewsGrid(){
        FrameLayout box=panel("background_more_news",140,70,680,400,this::hideServers);
        image(box,"project_news",160,6,360,85,null);
        image(box,"close_enabled",642,18,20,20,this::hideServers).setContentDescription("Закрыть новости");
        ScrollView scroll=new ScrollView(getContext());place(box,scroll,60,94,560,285);FrameLayout grid=new FrameLayout(getContext());scroll.addView(grid,new ScrollView.LayoutParams(560,((config.optJSONArray("news").length()+1)/2)*160));
        for(int i=0;i<config.optJSONArray("news").length();i++){final int index=i;image(grid,"original_news_"+i,(i%2)*285,5+(i/2)*160,245,138,()->showArticle(index,true)).setContentDescription("Архив новостей "+(i+1));}
    }
    private void showArticle(int index,boolean returnToGrid){
        Runnable close=returnToGrid?this::showNewsGrid:this::hideServers;
        FrameLayout box=panel("background_more_news",120,55,720,430,close);
        image(box,"close_enabled",682,15,20,20,close).setContentDescription("Закрыть статью");
        ScrollView scroll=new ScrollView(getContext());place(box,scroll,25,45,670,360);
        TextView body=new TextView(getContext());body.setText(config.optJSONArray("news").optJSONObject(index).optString("text").trim());body.setTextColor(Color.WHITE);body.setTypeface(bold);body.setTextSize(TypedValue.COMPLEX_UNIT_PX,18);body.setPadding(15,10,15,10);scroll.addView(body);
    }
    public void showFiles(){
        FrameLayout box=panel("background_settings",130,65,700,410,this::hideServers);
        text(box,"ФАЙЛЫ ИГРЫ",25,Color.WHITE,100,15,500,45,true,Gravity.CENTER);
        image(box,"close_enabled",663,17,20,20,this::hideServers).setContentDescription("Закрыть файлы игры");
        text(box,"Полный кэш Барвихи · "+String.format(java.util.Locale.ROOT,"%.2f",config.optJSONObject("gameResources").optLong("bytes")/1000000000.0)+" ГБ загрузки",20,Color.WHITE,35,76,630,32,true,Gravity.CENTER_VERTICAL);
        caption(box,config.optJSONObject("gameResources").optString("notice"),35,116,630,62);
        fileStatus=text(box,cacheText,17,Color.WHITE,35,182,630,50,true,Gravity.CENTER_VERTICAL);fileStatus.setContentDescription("Состояние файлов игры");
        if(cacheBusy){command(box,"Отменить загрузку",35,248,240,40,actions::cancel);command(box,"На главный экран",295,248,280,40,this::hideServers);}
        else{command(box,cacheInstalled?"Переустановить полный кэш":"Установить полный кэш",35,248,350,40,()->{hideServers();actions.install();});if(cacheInstalled)command(box,"Проверить файлы",403,248,240,40,actions::verify);}
        caption(box,"Встроенный игровой движок пока не подключён. Файлы карты и кэш устанавливаются отдельно от него.",35,307,630,50);
        TextView external=text(box,"Отдельный тест через ReSA",14,0xffaaaaaa,35,365,500,29,false,Gravity.CENTER_VERTICAL);external.setOnClickListener(v->actions.external());external.setContentDescription("Отдельный тест через ReSA");
    }
    public void setCacheState(boolean installed,boolean busy,float fraction,String status){
        boolean changedBusy=cacheBusy!=busy;
        cacheInstalled=installed;cacheBusy=busy;cacheProgress=fraction;cacheText=status;
        if(downloadTrack==null)return;
        downloadTrack.setVisibility(busy?VISIBLE:GONE);downloadFill.setVisibility(busy?VISIBLE:GONE);downloadCaption.setVisibility(busy?VISIBLE:GONE);
        FrameLayout.LayoutParams params=(FrameLayout.LayoutParams)downloadFill.getLayoutParams();params.width=Math.max(1,Math.round(900*Math.max(0,Math.min(1,fraction))));downloadFill.setLayoutParams(params);downloadCaption.setText(status);
        footer.setVisibility(busy?GONE:VISIBLE);if(!busy)footer.setText(status);
        playImage.setEnabled(!busy);playImage.setImageResource(resource(busy?"play_button_disabled":"play_button_enabled"));
        if(fileStatus!=null){fileStatus.setText(status);if(changedBusy)showFiles();}
    }
}
