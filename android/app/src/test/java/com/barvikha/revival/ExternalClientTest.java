package com.barvikha.revival;

import org.junit.Test;
import java.net.URI;
import static org.junit.Assert.*;

public class ExternalClientTest {
    @Test public void passesSelectedServerUsingPublishersContract() {
        URI link = ExternalClient.joinLink("80.66.71.42", 5125);
        assertEquals("resa", link.getScheme());
        assertEquals("connect", link.getHost());
        assertEquals("host=80.66.71.42&port=5125", link.getRawQuery());
        assertFalse(link.toString().contains("nickname"));
    }
    @Test public void rejectsInvalidAddressesAndQueryInjection() {
        for (String host : new String[]{"80.66.71.10&port=1", "256.1.1.1", "80.66.71", "https://example.com", "80.66.71.10\n"}) {
            try { ExternalClient.joinLink(host, 5125); fail(host); }
            catch (IllegalArgumentException expected) { }
        }
        for (int port : new int[]{-1, 0, 65536}) {
            try { ExternalClient.joinLink("80.66.71.10", port); fail("port=" + port); }
            catch (IllegalArgumentException expected) { }
        }
    }
}
