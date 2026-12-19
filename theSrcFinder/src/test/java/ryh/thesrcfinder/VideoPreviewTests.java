package ryh.thesrcfinder;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.*;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.web.server.ResponseStatusException;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.List;
import java.util.concurrent.TimeUnit;

import static org.junit.jupiter.api.Assertions.*;

class VideoPreviewTests {
    @TempDir Path temp;
    Path folder, cache;
    VideoPreviewController previews;

    @BeforeEach void setup() throws IOException {
        var mapper = new ObjectMapper();
        folder = Files.createDirectory(temp.resolve("videos"));
        cache = temp.resolve("cache");
        var file = temp.resolve("share.json");
        var roots = List.of(new Share.Root("媒体", folder.toString()));
        mapper.writeValue(file.toFile(), new Share.Config(null, roots, "", false, 11451, "test-1234"));
        previews = new VideoPreviewController(new Share(mapper, file.toString()), mapper, cache.toString());
    }

    @AfterEach void close() { previews.close(); }

    @Test void onlySharedVideos() throws IOException {
        Files.writeString(folder.resolve("notes.txt"), "test");
        assertEquals(415, assertThrows(ResponseStatusException.class,
                () -> previews.preview("媒体/notes.txt")).getStatusCode().value());
        assertEquals(404, assertThrows(ResponseStatusException.class,
                () -> previews.preview("unknown/file.mp4")).getStatusCode().value());
        assertFalse(Files.exists(cache));
    }

    private void writeVideo(Path file, int seconds) throws Exception {
        Process process = new ProcessBuilder("ffmpeg", "-nostdin", "-v", "error", "-y", "-f", "lavfi",
                "-i", "testsrc2=size=480x270:rate=10:duration=" + seconds, "-c:v", "mpeg4", file.toString())
                .redirectError(ProcessBuilder.Redirect.INHERIT).start();
        assertTrue(process.waitFor(15, TimeUnit.SECONDS));
        assertEquals(0, process.exitValue());
    }

    @Test void metadataFrameAndCacheInvalidation() throws Exception {
        for (String tool : List.of("ffmpeg", "ffprobe")) {
            try {
                var process = new ProcessBuilder(tool, "-version").redirectOutput(ProcessBuilder.Redirect.DISCARD).start();
                Assumptions.assumeTrue(process.waitFor() == 0);
            } catch (IOException e) {
                Assumptions.abort("FFmpeg tools unavailable");
            }
        }
        String name = "电影 #+%.MP4";
        Path file = folder.resolve(name);
        String path = "媒体/" + name;
        writeVideo(file, 3);
        var a = previews.preview(path);
        var b = previews.preview(path);
        var result = a.get(15, TimeUnit.SECONDS);
        assertEquals(3000L, result.durationMs());
        assertEquals("WEBP", new String(result.cover(), 8, 4, StandardCharsets.US_ASCII));
        assertArrayEquals(result.cover(), b.get().cover());
        assertArrayEquals(result.cover(), previews.preview(path).get().cover());
        writeVideo(file, 1);
        assertEquals(1000L, previews.preview(path).get(15, TimeUnit.SECONDS).durationMs());
        try (var files = Files.walk(cache)) {
            assertEquals(2, files.filter(Files::isRegularFile).count());
        }
    }
}
