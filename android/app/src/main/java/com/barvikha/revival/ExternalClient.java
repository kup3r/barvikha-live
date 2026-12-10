package com.barvikha.revival;

import java.net.URI;
import java.net.URISyntaxException;

/** Official ReSA join-link contract, verified against resa-mp.com/join and its APK. */
public final class ExternalClient {
    public static final String PACKAGE = "com.alyn.resamp";
    public static final String DOWNLOAD = "https://resa-mp.com/download?platform=android";

    public static URI joinLink(String host, int port) {
        // The launcher currently supports the reviewed IPv4 endpoints only.
        if (host == null || !host.matches("[0-9]{1,3}(\\.[0-9]{1,3}){3}") || port < 1 || port > 65535)
            throw new IllegalArgumentException("Неверный адрес сервера");
        for (String octet : host.split("\\.")) {
            if (Integer.parseInt(octet) > 255) throw new IllegalArgumentException("Неверный IPv4-адрес");
        }
        try {
            // No nickname/password: the publisher's documented link accepts host and port.
            return new URI("resa", "connect", null, "host=" + host + "&port=" + port, null);
        } catch (URISyntaxException ex) { throw new IllegalArgumentException(ex); }
    }
}
