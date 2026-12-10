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
    private int selected;

    public OriginalLauncherLayout(Context context, JSONObject data, String nick, int selectedIndex, Actions callbacks) {
        super(context); config=data; actions=callbacks; selected=selectedIndex;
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
        image(stage,"play_button_enabled",247,478,175,66,actions::play).setContentDescription("Играть через ReSA");
        image(stage,"last_news",582,52,257,111,null);
        image(stage,"original_news_1",585,164,250,141,()->actions.news(1));
        image(stage,"original_news_2",585,315,250,141,()->actions.news(2));
        TextView more=text(stage,"ЕЩЁ НОВОСТИ",11,Color.WHITE,654,456,114,29,false,Gravity.CENTER);
        GradientDrawable moreBackground=new GradientDrawable();moreBackground.setColor(0x775c4944);moreBackground.setCornerRadii(new float[]{0,0,0,0,12,12,12,12});more.setBackground(moreBackground);
        more.setOnClickListener(v->actions.news(-1));
        image(stage,"donate_enabled",924,204,36,130,actions::shop);
        image(stage,"logo",904,475,56,56,null);
        footer=text(stage,"Внешний ReSA · тест совместимости",7,0xffa28d83,75,528,800,10,false,Gravity.CENTER);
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
        if(overlay!=null)return;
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
    public void hideServers(){if(overlay!=null){stage.removeView(overlay);overlay=null;}}
}
