package okhttp3.zstd;

import okhttp3.CompressionInterceptor;
import okio.BufferedSource;
import okio.Source;

/**
 * Replaces OkHttp's zstd decompressor (it needs a native library that cannot be loaded on iOS).
 * It advertises an encoding name no server will ever answer with, so responses come back as gzip/br/plain.
 */
public final class Zstd implements CompressionInterceptor.DecompressionAlgorithm {
    public static final Zstd INSTANCE = new Zstd();
    private Zstd() {}
    @Override public String getEncoding() { return "x-roxy-no-zstd"; }
    @Override public Source decompress(BufferedSource compressedSource) {
        throw new UnsupportedOperationException("zstd is not available in Roxy");
    }
}
