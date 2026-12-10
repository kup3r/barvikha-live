package com.barvikha.revival;

import android.app.*;
import android.os.*;
import android.content.*;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.io.*;
import java.net.*;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.*;

public final class MainActivity extends Activity {
    private final ExecutorService worker=Executors.newFixedThreadPool(2);
    private final Handler handler=new Handler(Looper.getMainLooper());
    private JSONObject config;
    private android.content.SharedPreferences preferences;
    private OriginalLauncherLayout original;
    private int selected;
    private boolean refreshing,installing;
    private volatile Thread resourceThread;
    private volatile boolean cancelRequested;
    private long lastProgress;
    private String resourceStatus="Кэш ещё не установлен · встроенный клиент не подключён";

    @Override public void onCreate(Bundle saved){
        super.onCreate(saved);preferences=getSharedPreferences("launcher",MODE_PRIVATE);
        try(InputStream input=getAssets().open("launcher.json")){config=new JSONObject(new String(readLimited(input,1024*1024),java.nio.charset.StandardCharsets.UTF_8));}
        catch(Exception ex){throw new IllegalStateException("Cannot load launcher.json",ex);}
        selected=Math.min(Math.max(preferences.getInt("server",0),0),config.optJSONArray("servers").length()-1);
        original=new OriginalLauncherLayout(this,config,preferences.getString("nickname",""),selected,new OriginalLauncherLayout.Actions(){
            public void select(int index){selected=index;preferences.edit().putInt("server",index).apply();original.setSelected(index);}
            public void play(){original.showFiles();}
            public void settings(){original.showSettings();}
            public void news(int index){original.showNews(index);}
            public void shop(){original.showStore();}
            public void refresh(){refreshServers();}
            public void install(){startInstall();}
            public void cancel(){cancelResources();}
            public void verify(){verifyFiles();}
            public void external(){prepareExternal();}
            public void message(String title,String body){info(title,body);}
        });
        setContentView(original);
        if(Build.VERSION.SDK_INT>=30){android.view.WindowInsetsController controller=getWindow().getInsetsController();if(controller!=null){controller.hide(WindowInsets.Type.systemBars());controller.setSystemBarsBehavior(android.view.WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);}}
        else getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN|View.SYSTEM_UI_FLAG_HIDE_NAVIGATION|View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
        getWindow().getDecorView().post(()->{if(Build.VERSION.SDK_INT>=30&&getWindow().getInsetsController()!=null)getWindow().getInsetsController().hide(WindowInsets.Type.systemBars());});
        if(cacheDirectory()!=null)resourceStatus=hasFullCache()?"Полный кэш установлен. Встроенный движок пока не подключён.":"Установлена только база. Нужен полный кэш.";
        original.setCacheState(hasFullCache(),false,0,resourceStatus);
        refreshServers();
    }
    private void info(String title,String message){new AlertDialog.Builder(this).setTitle(title).setMessage(message).setPositiveButton("Понятно",null).show();}
    private static byte[] readLimited(InputStream input,int limit)throws IOException{
        ByteArrayOutputStream output=new ByteArrayOutputStream();byte[] buffer=new byte[8192];int count;
        while((count=input.read(buffer))!=-1){if(output.size()+count>limit)throw new IOException("Ответ сервера слишком большой");output.write(buffer,0,count);}return output.toByteArray();
    }
    private File cacheDirectory(){
        String relative=preferences.getString("activeCache","");if(!relative.matches("cache-[0-9a-f-]+"))return null;
        File directory=new File(getFilesDir(),relative);return directory.isDirectory()?directory:null;
    }
    private boolean hasFullCache(){return cacheDirectory()!=null&&preferences.getInt("cacheVersion",0)>=config.optJSONObject("gameResources").optInt("version",16);}
    private void refreshServers(){
        if(refreshing)return;refreshing=true;
        worker.submit(()->{
            HttpURLConnection connection=null;JSONArray remote=null;
            try{
                connection=(HttpURLConnection)new URL(config.getString("serversUrl")).openConnection();connection.setConnectTimeout(15000);connection.setReadTimeout(15000);connection.setRequestProperty("User-Agent","BarvikhaRevival/0.4");
                if(connection.getResponseCode()!=200)throw new IOException("HTTP "+connection.getResponseCode());
                try(InputStream input=connection.getInputStream()){remote=new JSONArray(new String(readLimited(input,1024*1024),java.nio.charset.StandardCharsets.UTF_8));}
            }catch(Exception ignored){}finally{if(connection!=null)connection.disconnect();}
            JSONArray loaded=remote;handler.post(()->{if(isDestroyed())return;if(loaded!=null)original.setServerStats(loaded);refreshing=false;});
        });
    }
    private void publish(float fraction,String text){handler.post(()->{if(!isDestroyed()){resourceStatus=text;original.setCacheState(hasFullCache(),installing,fraction,text);}});}
    private void updateProgress(long bytes,long total,String phase){
        long now=SystemClock.elapsedRealtime();if(now-lastProgress<200&&bytes!=total)return;lastProgress=now;
        float fraction=(float)bytes/Math.max(1,total);
        String text=phase+" · "+bytes/1048576+"/"+total/1048576+" МБ";
        if(phase.equals("Загрузка кэша"))fraction*=0.7f;
        else if(phase.equals("Распаковка кэша"))fraction=0.75f+0.25f*fraction;
        else if(phase.equals("Проверка SHA-256"))fraction=0.7f;
        else if(phase.equals("Проверка файлов")){text="Проверка: "+bytes+" / "+total;}
        publish(fraction,text);
    }
    private void startInstall(){
        if(installing)return;installing=true;cancelRequested=false;lastProgress=0;publish(0,"Подготовка загрузки…");
        worker.submit(()->{
            resourceThread=Thread.currentThread();if(cancelRequested)resourceThread.interrupt();
            File staging=new File(getFilesDir(),"staging-"+UUID.randomUUID());File archive=new File(getCacheDir(),"game-cache.zip");File committed=null;String result;
            try{
                CacheInstaller.checkInterrupted();JSONObject data=config.getJSONObject("gameResources");
                long packed=data.getLong("bytes"),unpacked=data.getLong("unpacked_bytes");
                long required=data.optLong("required_free_bytes",packed+unpacked+64L*1024*1024);
                if(getFilesDir().getUsableSpace()<required)throw new IOException("Недостаточно свободного места. Нужно около "+String.format(java.util.Locale.ROOT,"%.1f",required/1000000000.0)+" ГБ свободно.");
                JSONArray parts=data.optJSONArray("archives");if(parts==null){parts=new JSONArray();parts.put(data);}
                long expandedTotal=0;for(int i=0;i<parts.length();i++)expandedTotal+=parts.getJSONObject(i).getLong("unpacked_bytes");
                long downloaded=0,extracted=0;
                for(int i=0;i<parts.length();i++){
                    CacheInstaller.checkInterrupted();JSONObject part=parts.getJSONObject(i);
                    final int partIndex=i,partCount=parts.length();final long beforeDownload=downloaded,beforeExtract=extracted,expanded=expandedTotal;
                    long partPacked=part.getLong("bytes"),partExpanded=part.getLong("unpacked_bytes");
                    CacheInstaller.download(new URL(part.getString("url")),archive,partPacked,part.getString("sha256"),(bytes,total,phase)->{
                        float fraction=(float)((beforeDownload+bytes)*0.8/packed+beforeExtract*0.2/expanded);
                        long now=SystemClock.elapsedRealtime();if(now-lastProgress<250&&bytes!=total)return;lastProgress=now;
                        publish(fraction,phase.equals("Проверка SHA-256")?"Проверка архива "+(partIndex+1)+" / "+partCount:"Часть "+(partIndex+1)+" / "+partCount+": "+(beforeDownload+bytes)/1048576+" / "+packed/1048576+" МБ");
                    });
                    downloaded+=partPacked;final long downloadedNow=downloaded;
                    File target=part.optString("target","").isEmpty()?staging:CacheInstaller.safePath(staging.toPath().toAbsolutePath().normalize(),part.getString("target")).toFile();
                    CacheInstaller.Progress extraction=(bytes,total,phase)->{
                        long now=SystemClock.elapsedRealtime();if(now-lastProgress<250&&bytes!=total)return;lastProgress=now;
                        publish((float)(downloadedNow*0.8/packed+(beforeExtract+bytes)*0.2/expanded),"Распаковка части "+(partIndex+1)+" / "+partCount+": "+bytes/1048576+" / "+total/1048576+" МБ");
                    };
                    if(i==0)CacheInstaller.extract(archive,target,partExpanded,extraction);else CacheInstaller.merge(archive,target,partExpanded,extraction);
                    extracted+=partExpanded;Files.deleteIfExists(archive.toPath());
                }
                publish(0.99f,"Сохранение списка проверки файлов…");
                CacheInstaller.writeReceipt(staging,unpacked,data.getInt("files"));CacheInstaller.checkInterrupted();
                committed=new File(getFilesDir(),"cache-"+UUID.randomUUID());Files.move(staging.toPath(),committed.toPath());
                File old=cacheDirectory();
                if(!preferences.edit().putString("activeCache",committed.getName()).putInt("cacheVersion",data.getInt("version")).commit())throw new IOException("Не удалось сохранить установку");
                committed=null;if(old!=null)try{CacheInstaller.removeTree(old);}catch(IOException ignored){}
                result="Кэш установлен: "+data.getInt("files")+" файлов. Встроенный движок пока не подключён.";
            }catch(Exception ex){result=cancelRequested?"Загрузка отменена. Прежние файлы сохранены.":"Ошибка: "+ex.getMessage();}
            finally{
                try{CacheInstaller.removeTree(staging);if(committed!=null)CacheInstaller.removeTree(committed);Files.deleteIfExists(archive.toPath());}catch(IOException ignored){}
                resourceThread=null;Thread.interrupted();
            }
            String status=result;handler.post(()->{if(isDestroyed())return;installing=false;resourceStatus=status;original.setCacheState(hasFullCache(),false,1,status);});
        });
    }
    private void verifyFiles(){
        File active=cacheDirectory();if(installing||active==null)return;
        installing=true;cancelRequested=false;lastProgress=0;publish(0,"Проверка файлов…");
        worker.submit(()->{
            resourceThread=Thread.currentThread();if(cancelRequested)resourceThread.interrupt();String result;
            try{int count=CacheInstaller.verify(active,this::updateProgress);result="Проверено: "+count+" файлов. Встроенный движок пока не подключён.";}
            catch(Exception ex){result=cancelRequested?"Проверка отменена":"Ошибка проверки: "+ex.getMessage();}
            finally{resourceThread=null;Thread.interrupted();}
            String status=result;handler.post(()->{if(isDestroyed())return;installing=false;resourceStatus=status;original.setCacheState(hasFullCache(),false,1,status);});
        });
    }
    private void cancelResources(){cancelRequested=true;Thread thread=resourceThread;if(thread!=null)thread.interrupt();publish(0,"Отмена загрузки…");}
    private void prepareExternal(){
        preferences.edit().putString("nickname",original.nicknameEditor().getText().toString().trim()).apply();
        JSONObject server=config.optJSONArray("servers").optJSONObject(selected);
        android.net.Uri uri=android.net.Uri.parse(ExternalClient.joinLink(server.optString("host"),server.optInt("port")).toASCIIString());
        Intent intent=new Intent(Intent.ACTION_VIEW,uri);intent.setPackage(ExternalClient.PACKAGE);intent.addCategory(Intent.CATEGORY_BROWSABLE);
        try{startActivity(intent);}
        catch(ActivityNotFoundException ex){new AlertDialog.Builder(this).setTitle("Отдельный тест ReSA").setMessage("Это внешний клиент, не встроенная игра. Совместимость с Барвихой не подтверждена.").setPositiveButton("Официальный сайт",(d,w)->{try{startActivity(new Intent(Intent.ACTION_VIEW,android.net.Uri.parse(ExternalClient.DOWNLOAD)));}catch(ActivityNotFoundException ignored){info("ReSA",ExternalClient.DOWNLOAD);}}).setNegativeButton("Закрыть",null).show();}
    }
    @Override protected void onStop(){if(original!=null)preferences.edit().putString("nickname",original.nicknameEditor().getText().toString().trim()).apply();super.onStop();}
    @Override protected void onDestroy(){cancelRequested=true;worker.shutdownNow();handler.removeCallbacksAndMessages(null);super.onDestroy();}
}
