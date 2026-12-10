package com.barvikha.revival;

import android.app.*;
import android.os.*;
import android.content.*;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.io.*;
import java.net.*;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.*;

public final class MainActivity extends Activity {
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final Handler handler = new Handler(Looper.getMainLooper());
    private JSONObject config;
    private android.content.SharedPreferences preferences;
    private TextView message, online;
    private EditText nickname;
    private Spinner servers;
    private ProgressBar progress;
    private Button install, refresh;
    private Future<?> installation;
    private long lastProgress;
    private int selected;
    private boolean installing;
    private final int background = Color.rgb(15, 17, 24), white = Color.rgb(242, 244, 249);

    private OriginalLauncherLayout original;
    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        preferences = getSharedPreferences("launcher", MODE_PRIVATE);
        try (InputStream input = getAssets().open("launcher.json")) {
            config = new JSONObject(new String(readLimited(input, 1024 * 1024), java.nio.charset.StandardCharsets.UTF_8));
        } catch (Exception ex) { throw new IllegalStateException("Cannot load launcher.json", ex); }
        selected = Math.min(Math.max(preferences.getInt("server", 0), 0), config.optJSONArray("servers").length() - 1);
        if (Build.VERSION.SDK_INT >= 30) {
            android.view.WindowInsetsController controller=getWindow().getInsetsController();
            if(controller!=null){controller.hide(WindowInsets.Type.systemBars());controller.setSystemBarsBehavior(android.view.WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);}
        } else getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
        online = new TextView(this); refresh = new Button(this);
        original = new OriginalLauncherLayout(this, config, preferences.getString("nickname", ""), selected, new OriginalLauncherLayout.Actions() {
            public void select(int index) { selected=index; preferences.edit().putInt("server",index).apply(); original.setSelected(index); }
            public void play() { prepareLaunch(); }
            public void settings() { showSettings(); }
            public void news(int index) { showNews(index); }
            public void shop() { new AlertDialog.Builder(MainActivity.this).setTitle("Магазин").setMessage("Магазин возрождённого проекта ещё не подключён.").setPositiveButton("Закрыть",null).show(); }
            public void refresh() { refreshServers(); }
        });
        nickname = original.nicknameEditor();
        setContentView(original);
        getWindow().getDecorView().post(()->{if(Build.VERSION.SDK_INT>=30 && getWindow().getInsetsController()!=null)getWindow().getInsetsController().hide(WindowInsets.Type.systemBars());});
        refreshServers();
    }
    private void showSettings() {
        new AlertDialog.Builder(this).setTitle("Настройки")
            .setItems(new String[]{"Обновить онлайн", "Выбрать сервер", "Игровой клиент ReSA", "Архив кэша Барвихи"}, (dialog,which) -> {
                if(which==0) refreshServers();
                else if(which==1) original.showServers();
                else if(which==2) new AlertDialog.Builder(this).setTitle("Тест через ReSA")
                    .setMessage("Сервер открывается во внешнем ReSA. Для онлайн-игры ReSA требует свою учётную запись. Ник задаётся в ReSA. Совместимость с модом Барвихи ещё не подтверждена.")
                    .setPositiveButton("Понятно",null).show();
                else showCache();
            }).setNegativeButton("Закрыть",null).show();
    }
    private void showNews(int index) {
        JSONArray news=config.optJSONArray("news");
        if(news==null)return;
        if(index<0){String[] titles=new String[news.length()];for(int i=0;i<titles.length;i++){String body=news.optJSONObject(i).optString("text").trim();titles[i]=body.split("\\n")[0];}
            new AlertDialog.Builder(this).setTitle("Последние новости").setItems(titles,(d,i)->showNews(i)).setNegativeButton("Закрыть",null).show();return;}
        TextView text=label(news.optJSONObject(index).optString("text"),16,false);text.setPadding(dp(20),dp(10),dp(20),dp(10));
        ScrollView scroll=new ScrollView(this);scroll.addView(text);
        new AlertDialog.Builder(this).setTitle("Новости проекта").setView(scroll).setPositiveButton("Закрыть",null).show();
    }
    private void showCache() {
        LinearLayout box=new LinearLayout(this);box.setOrientation(LinearLayout.VERTICAL);box.setPadding(dp(20),dp(8),dp(20),dp(8));
        message=label("Этот архив нужен для разработки встроенного клиента. ReSA использует свои файлы и не импортирует этот кэш.",14,false);box.addView(message);
        progress=new ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal);progress.setMax(100);progress.setVisibility(installing?View.VISIBLE:View.GONE);box.addView(progress);
        install=button(installing?"Отменить загрузку":"Скачать базовый кэш",true);box.addView(install);
        install.setOnClickListener(v->{if(installing){if(installation!=null)installation.cancel(true);}else startInstall();});
        new AlertDialog.Builder(this).setTitle("Архив кэша Барвихи").setView(box).setNegativeButton("Закрыть",null).show();
    }

    private int dp(int value) { return Math.round(value * getResources().getDisplayMetrics().density); }
    private static byte[] readLimited(InputStream input, int limit) throws IOException {
        ByteArrayOutputStream output = new ByteArrayOutputStream();
        byte[] buffer = new byte[8192];
        int count;
        while ((count = input.read(buffer)) != -1) {
            if (output.size() + count > limit) throw new IOException("Ответ сервера слишком большой");
            output.write(buffer, 0, count);
        }
        return output.toByteArray();
    }
    private TextView label(String text, int size, boolean bold) {
        TextView view = new TextView(this);
        view.setText(text); view.setTextSize(size); view.setTextColor(white);
        view.setPadding(0, dp(9), 0, dp(9));
        if (bold) view.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        return view;
    }
    private Button button(String title, boolean primary) {
        Button view = new Button(this);
        view.setText(title); view.setAllCaps(false); view.setTextColor(white);
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(primary ? Color.rgb(84, 100, 225) : Color.rgb(34, 38, 52));
        shape.setCornerRadius(dp(12)); view.setBackground(shape);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(-1, dp(52));
        params.setMargins(0, dp(8), 0, dp(4)); view.setLayoutParams(params);
        return view;
    }
    private File cacheDirectory() {
        String relative = preferences.getString("activeCache", "");
        if (!relative.matches("cache-[0-9a-f-]+")) return null;
        File directory = new File(getFilesDir(), relative);
        return directory.isDirectory() ? directory : null;
    }
    private void refreshServers() {
        if(!refresh.isEnabled()) return;
        refresh.setEnabled(false);
        online.setText("Запрашиваем онлайн…");
        int selection = selected;
        worker.submit(() -> {
            String text;
            JSONArray[] loaded=new JSONArray[1];
            HttpURLConnection connection = null;
            try {
                connection = (HttpURLConnection) new URL(config.getString("serversUrl")).openConnection();
                connection.setConnectTimeout(15000); connection.setReadTimeout(15000);
                if (connection.getResponseCode() != 200) throw new IOException("HTTP " + connection.getResponseCode());
                byte[] bytes;
                try (InputStream input = connection.getInputStream()) { bytes = readLimited(input, 1024 * 1024); }
                if (bytes.length > 1024 * 1024) throw new IOException("Список серверов слишком большой");
                JSONArray remote = new JSONArray(new String(bytes, java.nio.charset.StandardCharsets.UTF_8));
                loaded[0]=remote;
                JSONObject server = config.getJSONArray("servers").getJSONObject(selection);
                String address = server.getString("host") + ":" + server.getInt("port");
                text = address + " · отсутствует в ответе сервиса";
                for (int i = 0; i < remote.length(); i++) {
                    JSONObject item = remote.getJSONObject(i);
                    if (address.equals(item.optString("address"))) {
                        text = address + " · " + item.getInt("players") + "/" + item.getInt("maxplayers") + " игроков (по данным API)";
                        break;
                    }
                }
            } catch (Exception ex) { text = "Не удалось обновить онлайн: " + ex.getMessage(); }
            finally { if (connection != null) connection.disconnect(); }
            String result = text;
            handler.post(() -> { if (loaded[0]!=null) original.setServerStats(loaded[0]); if (selected == selection) online.setText(result); refresh.setEnabled(true); });
        });
    }
    private void updateProgress(long bytes, long total, String phase) {
        long now = android.os.SystemClock.elapsedRealtime();
        if (now - lastProgress < 200 && bytes != total) return;
        lastProgress = now;
        handler.post(() -> {
            progress.setProgress((int) Math.min(100, bytes * 100 / Math.max(1, total)));
            message.setText(phase + " · " + (bytes / 1048576) + "/" + (total / 1048576) + " МБ");
        });
    }
    private void startInstall() {
        installing = true; install.setText("Отменить загрузку");
        install.setEnabled(false);
        progress.setVisibility(View.VISIBLE); progress.setProgress(0);
        installation = worker.submit(() -> {
            handler.post(() -> install.setEnabled(true));
            File staging = new File(getFilesDir(), "staging-" + UUID.randomUUID());
            File archive = new File(getCacheDir(), "game-cache.zip");
            File committed = null;
            try {
                JSONObject data = config.getJSONObject("androidCache");
                long packed = data.getLong("bytes"), unpacked = data.getLong("unpacked_bytes");
                if (getFilesDir().getUsableSpace() < packed + unpacked + 64L * 1024 * 1024) throw new IOException("Недостаточно свободного места");
                CacheInstaller.download(new URL(data.getString("url")), archive, packed, data.getString("sha256"), this::updateProgress);
                CacheInstaller.extract(archive, staging, unpacked, this::updateProgress);
                committed = new File(getFilesDir(), "cache-" + UUID.randomUUID());
                Files.move(staging.toPath(), committed.toPath());
                File old = cacheDirectory();
                if (!preferences.edit().putString("activeCache", committed.getName()).putInt("cacheVersion", data.getInt("version")).commit())
                    throw new IOException("Не удалось сохранить состояние установки");
                committed = null;
                if (old != null) try { CacheInstaller.removeTree(old); } catch (IOException ignored) { }
                handler.post(() -> message.setText("Базовый кэш установлен и проверен. Для входа нужны обновления игры и совместимый клиент."));
            } catch (Exception ex) {
                String error = Thread.currentThread().isInterrupted() ? "Загрузка отменена" : "Ошибка: " + ex.getMessage();
                handler.post(() -> message.setText(error));
            } finally {
                try {
                    CacheInstaller.removeTree(staging);
                    if (committed != null) CacheInstaller.removeTree(committed);
                    Files.deleteIfExists(archive.toPath());
                } catch (IOException ignored) { }
                handler.post(() -> { installing = false; progress.setVisibility(View.GONE); install.setEnabled(true); install.setText("Скачать базовый кэш"); });
            }
        });
    }
    private void prepareLaunch() {
        String name = nickname.getText().toString().trim();
        preferences.edit().putString("nickname", name).apply();
        JSONObject server = config.optJSONArray("servers").optJSONObject(selected);
        android.net.Uri uri = android.net.Uri.parse(ExternalClient.joinLink(server.optString("host"), server.optInt("port")).toASCIIString());
        Intent intent = new Intent(Intent.ACTION_VIEW, uri);
        intent.setPackage(ExternalClient.PACKAGE);
        intent.addCategory(Intent.CATEGORY_BROWSABLE);
        try {
            startActivity(intent);
            online.setText("Адрес передан в ReSA. Результат соединения смотри в игровом клиенте.");
            original.setStatus("Адрес передан в ReSA · результат соединения в игровом клиенте");
        } catch (ActivityNotFoundException ex) {
            new AlertDialog.Builder(this).setTitle("Установи клиент ReSA")
                .setMessage("Лаунчер может открыть выбранный сервер во внешнем ReSA. Его нужно установить отдельно с официального сайта. Совместимость с Барвихой пока не проверена.")
                .setPositiveButton("Официальный сайт", (dialog, which) -> {
                    try { startActivity(new Intent(Intent.ACTION_VIEW, android.net.Uri.parse(ExternalClient.DOWNLOAD))); }
                    catch (ActivityNotFoundException ignored) { Toast.makeText(this, ExternalClient.DOWNLOAD, Toast.LENGTH_LONG).show(); }
                }).setNegativeButton("Закрыть", null).show();
        }
    }
    @Override protected void onStop() {
        if (nickname != null) preferences.edit().putString("nickname", nickname.getText().toString().trim()).apply();
        super.onStop();
    }
    @Override protected void onDestroy() {
        worker.shutdownNow(); handler.removeCallbacksAndMessages(null); super.onDestroy();
    }
}
