package eu.kanade.tachiyomi.network.interceptor;

import java.io.IOException;
import kotlin.Unit;
import kotlin.jvm.functions.Function1;
import okhttp3.Interceptor;
import okhttp3.Request;
import okhttp3.Response;

/**
 * Roxy replacement for Suwayomi's CloudflareInterceptor (same constructor, same blocking behaviour for 403/503
 * Cloudflare pages) that also writes one "RXL ..." line per text response to the engine log: what the extension
 * actually receives (status, type, server, start of the body). Used to find out why some sources show empty lists.
 */
public final class CloudflareInterceptor implements Interceptor {
    public CloudflareInterceptor(Function1<? super String, Unit> setUserAgent) {}

    @Override
    public Response intercept(Interceptor.Chain chain) throws IOException {
        Request req = chain.request();
        long t0 = System.currentTimeMillis();
        Response resp = chain.proceed(req);
        try { log(req, resp, System.currentTimeMillis() - t0); } catch (Throwable ignored) {}
        String server = resp.header("Server");
        if ((resp.code() == 403 || resp.code() == 503) && ("cloudflare".equals(server) || "cloudflare-nginx".equals(server))) {
            resp.close();
            throw new IOException("Cloudflare protection blocked this request (HTTP " + resp.code() + ")");
        }
        return resp;
    }

    private static void log(Request req, Response resp, long ms) throws IOException {
        String ct = resp.header("Content-Type");
        if (ct == null || !(ct.contains("html") || ct.contains("json") || ct.contains("xml") || ct.contains("text"))) return;
        String head = resp.peekBody(1200).string().replaceAll("\\s+", " ");
        if (head.length() > 260) head = head.substring(0, 260);
        String ua = req.header("User-Agent");
        System.err.println("RXL " + req.method() + " " + req.url() + " -> " + resp.code() + " " + resp.protocol()
            + " " + ms + "ms ct=" + ct + " ce=" + resp.header("Content-Encoding") + " server=" + resp.header("Server")
            + " cfm=" + resp.header("cf-mitigated") + " | req[ae=" + req.header("Accept-Encoding") + " ref=" + req.header("Referer")
            + " ua=" + (ua == null ? "-" : ua.substring(0, Math.min(30, ua.length()))) + "] | body: " + head);
    }
}
