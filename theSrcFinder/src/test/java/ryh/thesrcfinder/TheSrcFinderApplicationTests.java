package ryh.thesrcfinder;

import com.fasterxml.jackson.databind.*;
import org.junit.jupiter.api.*;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.nio.file.*;
import java.util.*;

import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

class TheSrcFinderApplicationTests {
    @TempDir Path temp;
    final ObjectMapper json = new ObjectMapper();
    MockMvc http;
    Path root;
    SearchService search;

    @BeforeEach
    void setup() throws Exception {
        root = Files.createDirectory(temp.resolve("shared"));
        var config = temp.resolve("config.json");
        json.writeValue(config.toFile(), new Share.Config(root.toString(), null, "", false, 11451, "test-1234"));
        var share = new Share(json, config.toString());
        search = new SearchService(share);
        http = MockMvcBuilders.standaloneSetup(new FileController(share, search)).build();
    }

    @AfterEach void close() { search.close(); }

    @Test void currentLayerOnly() throws Exception {
        Files.createDirectory(root.resolve("empty"));
        Files.createDirectories(root.resolve("foo/bar"));
        Files.createFile(root.resolve("foo/bar/test.TXT"));
        Files.createFile(root.resolve("README"));
        http.perform(get("/files/list")).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(3))
                .andExpect(jsonPath("$[0].directory").value(true))
                .andExpect(jsonPath("$[2].name").value("README"));
        http.perform(get("/files/list").param("path", "empty"))
                .andExpect(content().json("[]"));
        http.perform(get("/files/list").param("path", "missing")).andExpect(status().isNotFound());
    }

    @Test void rangeAndUnicode() throws Exception {
        String name = "测试 #+%20.MP4";
        Files.writeString(root.resolve(name), "0123456789");
        http.perform(get("/files/content").param("path", name).header("Range","bytes=3-6"))
                .andExpect(status().isPartialContent()).andExpect(header().string("Content-Range","bytes 3-6/10"))
                .andExpect(content().string("3456"));
    }

    @Test void restrictToSharedFiles() throws Exception {
        for (String path : List.of("..", "C:/", "a\\b", "a/../b")) {
            http.perform(get("/files/list").param("path", path)).andExpect(status().isBadRequest());
        }
        http.perform(get("/files/content").param("path", "")).andExpect(status().isNotFound());
    }

    @Test void independentSearches() throws Exception {
        Path dir = Files.createDirectory(root.resolve("inner"));
        for (int i = 0; i < 110; i++) Files.writeString(dir.resolve("Test" + i + ".MP4"), "test");
        Files.createFile(root.resolve("test.mp4"));
        var a = search.start("", "test", ".mp4", 4);
        var b = search.start("inner", "TEST", "", 0);
        assertEquals(100, a.items().size());
        assertNotEquals(a.nextCursor(), b.nextCursor());
        var next = search.next(a.nextCursor());
        assertEquals(10, next.items().size());
        assertNull(next.nextCursor());
        assertEquals(10, search.next(b.nextCursor()).items().size());
        http.perform(get("/files/search").param("cursor", a.nextCursor())).andExpect(status().isGone());
        http.perform(get("/files/search")).andExpect(status().isBadRequest());
    }
}
