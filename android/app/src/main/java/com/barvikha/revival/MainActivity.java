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

    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        preferences = getSharedPreferences("launcher", MODE_PRIVATE);
        try (InputStream input = getAssets().open("launcher.json")) {
            config = new JSONObject(new String(readLimited(input, 1024 * 1024), java.nio.charset.StandardCharsets.UTF_8));
        } catch (Exception ex) { throw new IllegalStateException("Cannot load launcher.json", ex); }
        selected = Math.min(Math.max(preferences.getInt("server", 0), 0), config.optJSONArray("servers").length() - 1);
        getWindow().setStatusBarColor(background);
        getWindow().setNavigationBarColor(background);
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(background);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(24), dp(28), dp(24), dp(28));
        scroll.addView(root);
        if (Build.VERSION.SDK_INT >= 30) root.setOnApplyWindowInsetsListener((view, insets) -> {
            android.graphics.Insets bars = insets.getInsets(WindowInsets.Type.systemBars());
            view.setPadding(dp(24) + bars.left, dp(20) + bars.top, dp(24) + bars.right, dp(24) + bars.bottom);
            return insets;
        });
        root.addView(label("БАРВИХА", 38, true));
        TextView subtitle = label("ROLEPLAY  /  ВОЗРОЖДЕНИЕ", 12, true);
        subtitle.setTextColor(Color.rgb(147, 166, 246));
        root.addView(subtitle);
        ImageView artwork = new ImageView(this);
        artwork.setImageResource(com.barvikha.revival.R.drawable.launcher_art);
        artwork.setAdjustViewBounds(true);
        artwork.setScaleType(ImageView.ScaleType.CENTER_CROP);
        LinearLayout.LayoutParams artParams = new LinearLayout.LayoutParams(-1, dp(170));
        artParams.setMargins(0, dp(24), 0, dp(16));
        root.addView(artwork, artParams);
        root.addView(label("Твой персонаж", 18, true));
        nickname = new EditText(this);
        nickname.setSingleLine(true);
        nickname.setTextColor(white);
        nickname.setHintTextColor(Color.GRAY);
        nickname.setHint("Name_Surname");
        nickname.setInputType(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        nickname.setText(preferences.getString("nickname", ""));
        nickname.setFilters(new android.text.InputFilter[]{new android.text.InputFilter.LengthFilter(24)});
        root.addView(nickname, new LinearLayout.LayoutParams(-1, dp(56)));
        root.addView(label("Сервер", 18, true));
        servers = new Spinner(this);
        ArrayList<String> names = new ArrayList<>();
        JSONArray list = config.optJSONArray("servers");
        for (int i = 0; i < list.length(); i++) {
            JSONObject server = list.optJSONObject(i);
            names.add(String.format(Locale.ROOT, "%02d  ·  %s", i + 1, server.optString("name")));
        }
        ArrayAdapter<String> adapter = new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, names);
        servers.setAdapter(adapter);
        servers.setSelection(selected);
        root.addView(servers, new LinearLayout.LayoutParams(-1, dp(56)));
        online = label("Данные сервера ещё не запрошены", 14, false);
        root.addView(online);
        servers.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            public void onNothingSelected(AdapterView<?> parent) { }
            public void onItemSelected(AdapterView<?> parent, View view, int position, long id) {
                selected = position;
                preferences.edit().putInt("server", selected).apply();
                JSONObject s = config.optJSONArray("servers").optJSONObject(selected);
                online.setText(s.optString("host") + ":" + s.optInt("port") + " · статус не проверен");
            }
        });
        refresh = button("Обновить онлайн", false);
        refresh.setOnClickListener(v -> refreshServers());
        root.addView(refresh);
        root.addView(label("Файлы игры", 18, true));
        message = label(cacheDirectory() != null ? "Базовый Android-кэш установлен. Обновления игры ещё не применены." : "Базовый Android-кэш ещё не установлен", 14, false);
        root.addView(message);
        progress = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        progress.setMax(100);
        progress.setVisibility(View.GONE);
        root.addView(progress, new LinearLayout.LayoutParams(-1, dp(24)));
        install = button("Скачать базовый кэш", true);
        install.setOnClickListener(v -> {
            if (installing) {
                if (installation != null) installation.cancel(true);
                message.setText("Отмена загрузки…");
            } else startInstall();
        });
        root.addView(install);
        Button launch = button("Открыть сервер в ReSA · тест", false);
        launch.setOnClickListener(v -> prepareLaunch());
        root.addView(launch);
        TextView note = label("Нужен отдельно установленный ReSA. Совместимость с Барвихой ещё не подтверждена. Ник задаётся в ReSA; базовый кэш из этого лаунчера туда не передаётся.", 13, false);
        note.setTextColor(Color.rgb(239, 184, 122));
        note.setPadding(0, dp(16), 0, 0);
        root.addView(note);
        setContentView(scroll);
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
        refresh.setEnabled(false);
        online.setText("Запрашиваем онлайн…");
        int selection = selected;
        worker.submit(() -> {
            String text;
            HttpURLConnection connection = null;
            try {
                connection = (HttpURLConnection) new URL(config.getString("serversUrl")).openConnection();
                connection.setConnectTimeout(15000); connection.setReadTimeout(15000);
                if (connection.getResponseCode() != 200) throw new IOException("HTTP " + connection.getResponseCode());
                byte[] bytes;
                try (InputStream input = connection.getInputStream()) { bytes = readLimited(input, 1024 * 1024); }
                if (bytes.length > 1024 * 1024) throw new IOException("Список серверов слишком большой");
                JSONArray remote = new JSONArray(new String(bytes, java.nio.charset.StandardCharsets.UTF_8));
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
            handler.post(() -> { if (selected == selection) online.setText(result); refresh.setEnabled(true); });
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
