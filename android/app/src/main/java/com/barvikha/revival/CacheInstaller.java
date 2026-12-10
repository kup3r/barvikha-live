package com.barvikha.revival;

import java.io.*;
import java.net.*;
import java.nio.file.*;
import java.security.*;
import java.util.*;
import java.util.zip.*;

/** Data installer only. Executable game code is never downloaded or loaded here. */
public final class CacheInstaller {
    public interface Progress { void update(long bytes, long total, String phase); }

    public static String sha256(File file) throws IOException {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            try (InputStream input = new FileInputStream(file)) {
                byte[] buf = new byte[128 * 1024];
                int count;
                while ((count = input.read(buf)) != -1) {
                    checkInterrupted();
                    digest.update(buf, 0, count);
                }
            }
            StringBuilder hex = new StringBuilder();
            for (byte value : digest.digest()) hex.append(String.format(Locale.ROOT, "%02x", value & 255));
            return hex.toString();
        } catch (NoSuchAlgorithmException ex) { throw new IllegalStateException(ex); }
    }

    static void checkInterrupted() throws InterruptedIOException {
        if (Thread.currentThread().isInterrupted()) throw new InterruptedIOException("Установка отменена");
    }

    public static void download(URL url, File destination, long expectedBytes, String expectedHash, Progress progress) throws IOException {
        if (!"https".equals(url.getProtocol())) throw new IOException("Для загрузки требуется HTTPS");
        if (expectedBytes <= 0 || !expectedHash.matches("[0-9a-f]{64}")) throw new IOException("Некорректный манифест кэша");
        HttpURLConnection connection = (HttpURLConnection) url.openConnection();
        connection.setConnectTimeout(20000);
        connection.setReadTimeout(30000);
        connection.setInstanceFollowRedirects(false);
        File partial = new File(destination + ".part");
        try {
            if (connection.getResponseCode() != 200) throw new IOException("HTTP " + connection.getResponseCode());
            long declared = connection.getContentLengthLong();
            if (declared >= 0 && declared != expectedBytes) throw new IOException("Размер архива на сервере изменился");
            long done = 0;
            try (InputStream input = connection.getInputStream(); OutputStream output = new FileOutputStream(partial)) {
                byte[] buf = new byte[128 * 1024];
                int count;
                while ((count = input.read(buf)) != -1) {
                    checkInterrupted();
                    done += count;
                    if (done > expectedBytes) throw new IOException("Архив превышает размер из манифеста");
                    output.write(buf, 0, count);
                    progress.update(done, expectedBytes, "Загрузка кэша");
                }
            }
            if (done != expectedBytes) throw new IOException("Архив загружен не полностью");
            progress.update(done, expectedBytes, "Проверка SHA-256");
            if (!sha256(partial).equals(expectedHash)) throw new IOException("Контрольная сумма кэша не совпала");
            Files.move(partial.toPath(), destination.toPath(), StandardCopyOption.REPLACE_EXISTING);
        } finally {
            connection.disconnect();
            if (partial.exists()) Files.delete(partial.toPath());
        }
    }

    static Path safePath(Path root, String name) throws IOException {
        if (name.isEmpty() || name.indexOf('\\') >= 0 || name.indexOf(':') >= 0 || name.startsWith("/") || name.chars().anyMatch(c -> c < 32))
            throw new IOException("Недопустимый путь в архиве");
        for (String part : name.split("/")) if (part.equals("..") || part.equals(".")) throw new IOException("Выход за папку кэша");
        Path resolved = root.resolve(name).normalize();
        if (!resolved.startsWith(root) || resolved.equals(root)) throw new IOException("Выход за папку кэша");
        return resolved;
    }

    /** Extracts into a NEW staging directory. Failed installs do not change the active cache. */
    public static void extract(File archive, File staging, long maxBytes, Progress progress) throws IOException {
        extractInternal(archive,staging,maxBytes,false,progress);
    }
    public static void merge(File archive, File staging, long maxBytes, Progress progress) throws IOException {
        extractInternal(archive,staging,maxBytes,true,progress);
    }
    private static void extractInternal(File archive, File staging, long maxBytes, boolean merge, Progress progress) throws IOException {
        Path root = staging.toPath().toAbsolutePath().normalize();
        if (!merge && Files.exists(root)) throw new IOException("Папка установки уже существует");
        Files.createDirectories(root);
        long total = 0;
        int entries = 0;
        Set<Path> seen = new HashSet<>();
        try (ZipInputStream zip = new ZipInputStream(new BufferedInputStream(new FileInputStream(archive)))) {
            ZipEntry entry;
            byte[] buffer = new byte[128 * 1024];
            while ((entry = zip.getNextEntry()) != null) {
                checkInterrupted();
                if (++entries > 100000) throw new IOException("Слишком много файлов в архиве");
                Path path = safePath(root, entry.getName());
                if (!seen.add(path)) throw new IOException("Повторяющийся путь в архиве");
                if (entry.isDirectory()) Files.createDirectories(path);
                else {
                    Files.createDirectories(path.getParent());
                    if(Files.exists(path,LinkOption.NOFOLLOW_LINKS)){
                        if(!merge||!Files.isRegularFile(path,LinkOption.NOFOLLOW_LINKS))throw new IOException("Конфликт пути обновления");
                        Files.delete(path);
                    }
                    try (OutputStream output = Files.newOutputStream(path, StandardOpenOption.CREATE_NEW)) {
                        int count;
                        while ((count = zip.read(buffer)) != -1) {
                            checkInterrupted();
                            total += count;
                            if (total > maxBytes) throw new IOException("Распакованный кэш превышает лимит");
                            output.write(buffer, 0, count);
                            progress.update(total, maxBytes, "Распаковка кэша");
                        }
                    }
                }
                zip.closeEntry();
            }
            if (entries == 0) throw new IOException("Архив пуст");
        } catch (IOException | RuntimeException ex) {
            removeTree(staging);
            throw ex;
        }
    }

    public static void removeTree(File directory) throws IOException {
        // Only used with private app staging directories, never with a user-selected path.
        if (Files.isSymbolicLink(directory.toPath())) { Files.delete(directory.toPath()); return; }
        File[] children = directory.listFiles();
        if (children != null) for (File child : children) removeTree(child);
        Files.deleteIfExists(directory.toPath());
    }

    public static void writeReceipt(File directory, long expectedBytes, int expectedFiles) throws IOException {
        Path root=directory.toPath().toAbsolutePath().normalize();
        List<Path> files=new ArrayList<>();
        try(java.util.stream.Stream<Path> stream=Files.walk(root)) {
            stream.filter(p->Files.isRegularFile(p,LinkOption.NOFOLLOW_LINKS)).forEach(files::add);
        }
        long total=0;
        for(Path file:files)total+=Files.size(file);
        if(total!=expectedBytes || files.size()!=expectedFiles)throw new IOException("Состав базового архива изменился");
        try(DataOutputStream output=new DataOutputStream(new BufferedOutputStream(Files.newOutputStream(root.resolve(".base-receipt"),StandardOpenOption.CREATE_NEW)))) {
            output.writeUTF("BARVIKHA-BASE-1");output.writeInt(files.size());
            for(Path file:files){checkInterrupted();output.writeUTF(root.relativize(file).toString().replace(File.separatorChar,'/'));output.writeLong(Files.size(file));output.writeUTF(sha256(file.toFile()));}
        }
    }
    public static int verify(File directory, Progress progress) throws IOException {
        Path root=directory.toPath().toAbsolutePath().normalize();
        if(!Files.isRegularFile(root.resolve(".base-receipt"),LinkOption.NOFOLLOW_LINKS))throw new IOException("Нет списка проверки. Переустанови базовые файлы.");
        try(DataInputStream input=new DataInputStream(new BufferedInputStream(Files.newInputStream(root.resolve(".base-receipt"))))) {
            if(!"BARVIKHA-BASE-1".equals(input.readUTF()))throw new IOException("Нет списка проверки. Переустанови базовые файлы.");
            int count=input.readInt();if(count<1||count>100000)throw new IOException("Некорректный список файлов");
            for(int i=0;i<count;i++){
                checkInterrupted();Path path=safePath(root,input.readUTF());long bytes=input.readLong();String hash=input.readUTF();
                if(!Files.isRegularFile(path,LinkOption.NOFOLLOW_LINKS)||Files.size(path)!=bytes||!sha256(path.toFile()).equals(hash))throw new IOException("Файл повреждён: "+root.relativize(path));
                progress.update(i+1,count,"Проверка файлов");
            }
            return count;
        }
    }
}
