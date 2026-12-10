package com.barvikha.revival;

import org.junit.Test;
import org.junit.Rule;
import org.junit.rules.TemporaryFolder;
import java.io.*;
import java.nio.file.*;
import java.util.zip.*;
import static org.junit.Assert.*;

public class CacheInstallerTest {
    @Rule public TemporaryFolder temp = new TemporaryFolder();
    private File zip(String name, byte[] contents) throws Exception {
        File file = temp.newFile();
        try (ZipOutputStream output = new ZipOutputStream(new FileOutputStream(file))) {
            output.putNextEntry(new ZipEntry(name)); output.write(contents); output.closeEntry();
        }
        return file;
    }
    @Test public void installsAndVerifiesBytes() throws Exception {
        File staging = new File(temp.getRoot(), "new-cache");
        CacheInstaller.extract(zip("SAMP/settings.ini", "[client]".getBytes()), staging, 100, (a,b,c) -> {});
        assertEquals("[client]", new String(Files.readAllBytes(new File(staging, "SAMP/settings.ini").toPath()), java.nio.charset.StandardCharsets.UTF_8));
    }
    @Test public void rejectsTraversalWithoutTouchingActiveCache() throws Exception {
        File active = temp.newFile("active.txt"); Files.write(active.toPath(), "keep".getBytes(java.nio.charset.StandardCharsets.UTF_8));
        for (String name : new String[]{"../active.txt", "/absolute.txt", "C:/escape.txt", "SAMP/../../escape.txt", "SAMP\\escape.txt"}) {
            File staging = new File(temp.getRoot(), "staging");
            try { CacheInstaller.extract(zip(name, "replace".getBytes()), staging, 100, (a,b,c) -> {}); fail(name); }
            catch (IOException expected) { assertFalse(staging.exists()); }
            assertEquals("keep", new String(Files.readAllBytes(active.toPath()), java.nio.charset.StandardCharsets.UTF_8));
        }
    }
    @Test public void rejectsExpansionBeyondManifestAndRemovesStaging() throws Exception {
        File staging = new File(temp.getRoot(), "staging");
        try { CacheInstaller.extract(zip("large.dat", new byte[2048]), staging, 100, (a,b,c) -> {}); fail(); }
        catch (IOException expected) { assertFalse(staging.exists()); }
    }
    @Test public void refusesExistingInstallationDirectory() throws Exception {
        File staging = temp.newFolder("staging");
        File kept = new File(staging, "old.txt"); Files.write(kept.toPath(), "keep".getBytes(java.nio.charset.StandardCharsets.UTF_8));
        try { CacheInstaller.extract(zip("new.txt", new byte[]{1}), staging, 100, (a,b,c) -> {}); fail(); }
        catch (IOException expected) { assertEquals("keep", new String(Files.readAllBytes(kept.toPath()), java.nio.charset.StandardCharsets.UTF_8)); }
    }
    @Test public void hashesInChunks() throws Exception {
        File file = temp.newFile(); Files.write(file.toPath(), "abc".getBytes(java.nio.charset.StandardCharsets.UTF_8));
        assertEquals("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", CacheInstaller.sha256(file));
    }
    @Test public void detectsChangedInstalledFiles() throws Exception {
        File staging=new File(temp.getRoot(),"installed");
        CacheInstaller.extract(zip("models/data.bin",new byte[]{1,2,3}),staging,3,(a,b,c)->{});
        CacheInstaller.writeReceipt(staging,3,1);
        assertEquals(1,CacheInstaller.verify(staging,(a,b,c)->{}));
        Files.write(new File(staging,"models/data.bin").toPath(),new byte[]{3,2,1});
        try{CacheInstaller.verify(staging,(a,b,c)->{});fail("Modified data accepted");}catch(IOException expected){}
    }
    @Test public void mergesUpdateArchiveInsideStagingDirectory() throws Exception {
        File staging=new File(temp.getRoot(),"new-installation");
        CacheInstaller.extract(zip("SAMP/settings.ini",new byte[]{1,2}),staging,2,(a,b,c)->{});
        File keep=new File(staging,"keep.bin");Files.write(keep.toPath(),new byte[]{3});
        CacheInstaller.merge(zip("settings.ini",new byte[]{4}),new File(staging,"SAMP"),1,(a,b,c)->{});
        assertArrayEquals(new byte[]{4},Files.readAllBytes(new File(staging,"SAMP/settings.ini").toPath()));
        assertArrayEquals(new byte[]{3},Files.readAllBytes(keep.toPath()));
        CacheInstaller.writeReceipt(staging,2,2);assertEquals(2,CacheInstaller.verify(staging,(a,b,c)->{}));
    }
}
