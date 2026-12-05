package okhttp3.brotli;

import okhttp3.CompressionInterceptor;
import okio.BufferedSource;
import okio.Source;

/**
 * Replaces OkHttp's brotli algorithm. Servers behind Cloudflare answer "br" whenever it is offered, and on the
 * built-in engine those brotli responses reached the extensions as empty pages. Advertising a name no server knows
 * makes them fall back to gzip, which works.
 */
public final class Brotli implements CompressionInterceptor.DecompressionAlgorithm {
    public static final Brotli INSTANCE = new Brotli();
    private Brotli() {}
    @Override public String getEncoding() { return "x-roxy-no-br"; }
    @Override public Source decompress(BufferedSource compressedSource) {
        throw new UnsupportedOperationException("brotli is disabled in Roxy");
    }
}
