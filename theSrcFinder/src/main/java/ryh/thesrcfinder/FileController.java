package ryh.thesrcfinder;

import org.springframework.core.io.FileSystemResource;
import org.springframework.core.io.Resource;
import org.springframework.http.*;
import org.springframework.web.bind.annotation.*;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;

import static org.springframework.http.HttpStatus.*;

@RestController
@RequestMapping("/files")
final class FileController {
    private final Share share;
    private final SearchService search;

    FileController(Share share, SearchService search) {
        this.share = share;
        this.search = search;
    }

    @GetMapping("/info")
    Map<String, Object> info() {
        return Map.of("serverId", share.config.serverId(), "version", 2);
    }

    @GetMapping("/list")
    List<Share.Entry> list(@RequestParam(defaultValue = "") String path) throws IOException {
        if (share.virtualRoot(path)) return share.rootEntries();
        var dir = share.resolve(path, true);
        List<Share.Entry> items = new ArrayList<>();
        try (DirectoryStream<Path> children = Files.newDirectoryStream(dir.path())) {
            for (Path child : children) {
                try {
                    var attrs = share.attributes(child);
                    if (share.safe(dir.mount(), child, attrs)) items.add(share.entry(dir, child, attrs));
                } catch (NoSuchFileException | AccessDeniedException ignored) {
                    // One child can disappear during enumeration.
                }
            }
        }
        items.sort(Comparator.comparing(Share.Entry::directory).reversed()
                .thenComparing(Share.Entry::name, String.CASE_INSENSITIVE_ORDER));
        return items;
    }

    @GetMapping("/search")
    SearchService.Page search(@RequestParam(defaultValue = "") String path,
                              @RequestParam(defaultValue = "") String name,
                              @RequestParam(defaultValue = "") String type,
                              @RequestParam(defaultValue = "0") long minBytes,
                              @RequestParam(required = false) String cursor) throws IOException {
        return cursor == null ? search.start(path, name, type, minBytes) : search.next(cursor);
    }

    @GetMapping("/content")
    ResponseEntity<Resource> content(@RequestParam String path) throws IOException {
        Path file = share.resolve(path, false).path();
        MediaType detected = MediaTypeFactory.getMediaType(file.getFileName().toString())
                .orElse(MediaType.APPLICATION_OCTET_STREAM);
        boolean media = Set.of("image", "video", "audio").contains(detected.getType())
                && !detected.getSubtype().contains("svg");
        var disposition = (media ? ContentDisposition.inline() : ContentDisposition.attachment())
                .filename(file.getFileName().toString(), StandardCharsets.UTF_8).build();
        // Spring handles Range/If-Modified-Since on file-backed resources without loading them into heap.
        return ResponseEntity.ok().contentType(media ? detected : MediaType.APPLICATION_OCTET_STREAM)
                .lastModified(Files.getLastModifiedTime(file).toMillis())
                .header(HttpHeaders.CONTENT_DISPOSITION, disposition.toString())
                .header("X-Content-Type-Options", "nosniff")
                .body(new FileSystemResource(file));
    }

    @ExceptionHandler({IOException.class, DirectoryIteratorException.class, InvalidPathException.class})
    ResponseEntity<Void> onFileError(Exception ex) {
        HttpStatus status = ex instanceof NoSuchFileException ? NOT_FOUND
                : ex instanceof AccessDeniedException ? FORBIDDEN
                : ex instanceof InvalidPathException ? BAD_REQUEST : INTERNAL_SERVER_ERROR;
        return ResponseEntity.status(status).build();
    }
}
