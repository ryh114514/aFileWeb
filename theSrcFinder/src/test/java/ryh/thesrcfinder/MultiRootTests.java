package ryh.thesrcfinder;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.*;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.io.IOException;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;

import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

class MultiRootTests {
    @TempDir Path temp;
    final ObjectMapper json = new ObjectMapper();
    Path a, b;
    Share.Root first, second;
    SearchService search;
    MockMvc http;

    @BeforeEach void prepare() throws IOException {
        a = Files.createDirectory(temp.resolve("a"));
        b = Files.createDirectory(temp.resolve("b"));
        first = new Share.Root("电影 #1", a.toString());
        second = new Share.Root("照片", b.toString());
    }

    Share configure(String root, List<Share.Root> roots) throws IOException {
        var file = temp.resolve("share.json");
        json.writeValue(file.toFile(), new Share.Config(root, roots, "https://media.test/base", false, 11451, "test-1234"));
        return new Share(json, file.toString());
    }

    void start(Share.Root... roots) throws IOException {
        Share share = configure(null, List.of(roots));
        search = new SearchService(share);
        http = MockMvcBuilders.standaloneSetup(new FileController(share, search)).build();
    }

    @AfterEach void close() { if (search != null) search.close(); }

    @Test void virtualDirectoryAndDistinctFiles() throws Exception {
        Files.writeString(a.resolve("同名 +%.mp4"), "abcdef");
        Files.writeString(b.resolve("同名 +%.mp4"), "123456");
        start(first, second);
        http.perform(get("/files/list")).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(2))
                .andExpect(jsonPath("$[0].path").value("电影 #1"))
                .andExpect(jsonPath("$[0].directory").value(true))
                .andExpect(jsonPath("$[1].name").value("照片"));
        http.perform(get("/files/list").param("path", "电影 #1"))
                .andExpect(jsonPath("$[0].path").value("电影 #1/同名 +%.mp4"));
        var all = search.start("", "同名", "MP4", 0).items();
        assertEquals(2, all.size());
        for (var item : all) {
            assertTrue(item.url().startsWith("https://media.test/base/files/content?path="));
            String decoded = URLDecoder.decode(item.url().split("path=")[1], StandardCharsets.UTF_8);
            assertEquals(item.path(), decoded);
            http.perform(get("/files/content").param("path", decoded).header("Range", "bytes=1-3"))
                    .andExpect(status().isPartialContent())
                    .andExpect(content().string(decoded.startsWith("照片/") ? "234" : "bcd"));
        }
        assertEquals(1, search.start("照片", "同名", "", 0).items().size());
        http.perform(get("/files/list").param("path", "unknown")).andExpect(status().isNotFound());
        http.perform(get("/files/content").param("path", "照片")).andExpect(status().isNotFound());
        http.perform(get("/files/content").param("path", "")).andExpect(status().isNotFound());
    }

    @Test void overlapAndPaging() throws Exception {
        var nested = Files.createDirectory(a.resolve("nested"));
        for (int i = 0; i < 100; i++) Files.createFile(a.resolve("file" + i + ".jpg"));
        Files.createFile(nested.resolve("one.jpg"));
        Files.createFile(b.resolve("two.jpg"));
        start(first, second, new Share.Root("收藏", nested.toString()));
        var page = search.start("", "", "jpg", 0);
        assertEquals(100, page.items().size());
        var tail = search.next(page.nextCursor());
        assertEquals(List.of("照片/two.jpg", "收藏/one.jpg"), tail.items().stream().map(Share.Entry::path).toList());
        assertNull(tail.nextCursor());
        assertEquals("电影 #1/nested/one.jpg", search.start("电影 #1", "one", "", 0).items().get(0).path());
    }

    @Test void invalidConfigurationFailsEarly() {
        assertThrows(IOException.class, () -> configure(null, List.of()));
        assertThrows(IOException.class, () -> configure(a.toString(), List.of(second)));
        assertThrows(IOException.class, () -> configure(null, List.of(first, new Share.Root("other", a.toString()))));
        assertThrows(IOException.class, () -> configure(null, List.of(first, new Share.Root("电影 #1", b.toString()))));
        assertThrows(IOException.class, () -> configure(null, List.of(new Share.Root("bad/name", a.toString()))));
        assertThrows(IOException.class, () -> configure(null, List.of(new Share.Root("missing", temp.resolve("missing").toString()))));
    }

    @Test void driveCanBeExplicitlyConfigured() throws Exception {
        Path drive = a.getRoot();
        var named = configure(null, List.of(new Share.Root("Drive", drive.toString())));
        assertEquals(drive.toRealPath(), named.resolve("Drive", true).path());
        var legacy = configure(drive.toString(), null);
        assertEquals(drive.toRealPath(), legacy.resolve("", true).path());
    }
}
