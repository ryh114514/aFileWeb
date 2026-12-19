package ryh.thesrcfinder;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.annotation.PreDestroy;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.*;
import java.util.concurrent.*;

import static org.springframework.http.HttpStatus.*;

@RestController
final class VideoPreviewController {
    record Preview(Long durationMs, byte[] cover) {}
    private static final Set<String> VIDEO = Set.of("mp4", "mov", "avi", "mkv", "webm", "m4v", "ts");
    private static final String FORMATS = "mov,mp4,m4a,3gp,3g2,mj2,matroska,webm,avi,mpegts";
    private final Share share;
    private final ObjectMapper mapper;
    private final Path cache;
    private final ThreadPoolExecutor workers = new ThreadPoolExecutor(2, 2, 0, TimeUnit.SECONDS,
            new ArrayBlockingQueue<>(32), r -> new Thread(r, "video-preview"));
    private final Map<String, CompletableFuture<Preview>> active = new ConcurrentHashMap<>();

    VideoPreviewController(Share share, ObjectMapper mapper,
                           @Value("${video.cache:video-cache}") String cache) {
        this.share = share;
        this.mapper = mapper;
        this.cache = Path.of(cache).toAbsolutePath();
    }

    @GetMapping("/files/video")
    CompletableFuture<Preview> preview(@RequestParam String path) throws IOException {
        Path source;
        try {
            source = share.resolve(path, false).path();
        } catch (NoSuchFileException e) {
            throw new ResponseStatusException(NOT_FOUND);
        } catch (AccessDeniedException e) {
            throw new ResponseStatusException(FORBIDDEN);
        }
        String name = source.getFileName().toString();
        int dot = name.lastIndexOf('.');
        if (dot < 0 || !VIDEO.contains(name.substring(dot + 1).toLowerCase(Locale.ROOT)))
            throw new ResponseStatusException(UNSUPPORTED_MEDIA_TYPE);
        String key = fingerprint(source);
        Path file = cache.resolve(key.substring(0, 2)).resolve(key + ".json");
        if (Files.isRegularFile(file)) {
            try {
                return CompletableFuture.completedFuture(mapper.readValue(file.toFile(), Preview.class));
            } catch (IOException ignored) {
                // Rebuild incomplete cache files.
            }
        }

        CompletableFuture<Preview> job = new CompletableFuture<>();
        var existing = active.putIfAbsent(key, job);
        if (existing != null) return existing;
        try {
            workers.execute(() -> {
                try {
                    if (!source.equals(share.resolve(path, false).path())) throw new IOException("Source changed");
                    Files.createDirectories(file.getParent());
                    Preview result = generate(source);
                    if (!key.equals(fingerprint(source))) throw new IOException("Source changed");
                    if (result.cover() != null) save(file, result);
                    job.complete(result);
                } catch (Exception e) {
                    job.completeExceptionally(new ResponseStatusException(UNPROCESSABLE_ENTITY, "Preview unavailable", e));
                } finally {
                    active.remove(key, job);
                }
            });
        } catch (RejectedExecutionException e) {
            active.remove(key, job);
            job.completeExceptionally(new ResponseStatusException(SERVICE_UNAVAILABLE));
        }
        return job;
    }

    private String fingerprint(Path file) throws IOException {
        var attrs = share.attributes(file);
        String id = file + "\n" + attrs.size() + "\n" + attrs.lastModifiedTime();
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(id.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }

    private void save(Path file, Preview preview) throws IOException {
        Path temp = Files.createTempFile(file.getParent(), "preview-", ".tmp");
        try {
            mapper.writeValue(temp.toFile(), preview);
            Files.move(temp, file, StandardCopyOption.REPLACE_EXISTING);
        } finally {
            Files.deleteIfExists(temp);
        }
    }

    private Preview generate(Path file) throws IOException, InterruptedException {
        Long duration = null;
        byte[] metadata = run("ffprobe", "-v", "error", "-protocol_whitelist", "file",
                "-format_whitelist", FORMATS, "-select_streams", "v:0",
                "-show_entries", "format=duration:stream=duration", "-of", "json", file.toString());
        if (metadata != null) {
            JsonNode info = mapper.readTree(metadata);
            double seconds = info.path("format").path("duration").asDouble();
            if (!(seconds > 0)) seconds = info.path("streams").path(0).path("duration").asDouble();
            if (Double.isFinite(seconds) && seconds > 0) duration = Math.round(seconds * 1000);
        }
        double seek = duration == null ? 0 : duration / 10000.0;
        byte[] image = frame(file, seek);
        if (image == null && seek > 0) image = frame(file, 0);
        if (image == null && duration == null) throw new IOException("No video metadata or frame");
        return new Preview(duration, image);
    }

    private byte[] frame(Path file, double seconds) throws IOException, InterruptedException {
        return run("ffmpeg", "-nostdin", "-v", "error", "-protocol_whitelist", "file",
                "-format_whitelist", FORMATS, "-threads", "2", "-ss", Double.toString(seconds),
                "-i", file.toString(), "-map", "0:V:0", "-an", "-sn", "-dn",
                "-frames:v", "1", "-vf", "scale=320:320:force_original_aspect_ratio=decrease:force_divisible_by=2",
                "-c:v", "libwebp", "-quality", "75", "-f", "image2pipe", "pipe:1");
    }

    // Keep stdout away from a blocking pipe. A damaged file must not occupy a worker indefinitely.
    private byte[] run(String... args) throws IOException, InterruptedException {
        Path output = Files.createTempFile(cache, "media-", ".tmp");
        try {
            Process process = new ProcessBuilder(args).redirectOutput(output.toFile())
                    .redirectError(ProcessBuilder.Redirect.DISCARD).start();
            try {
                if (!process.waitFor(8, TimeUnit.SECONDS) || process.exitValue() != 0) return null;
                long length = Files.size(output);
                return length > 0 && length < 512 * 1024 ? Files.readAllBytes(output) : null;
            } finally {
                if (process.isAlive()) process.destroyForcibly().waitFor();
            }
        } finally {
            Files.deleteIfExists(output);
        }
    }

    @PreDestroy
    void close() {
        workers.shutdownNow();
        active.values().forEach(job -> job.cancel(true));
    }
}
