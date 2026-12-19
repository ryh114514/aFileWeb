package ryh.thesrcfinder;

import jakarta.annotation.PreDestroy;
import org.springframework.scheduling.annotation.EnableScheduling;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.io.IOException;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.TimeUnit;

import static org.springframework.http.HttpStatus.*;

@Service
@EnableScheduling
class SearchService {
    record Page(List<Share.Entry> items, String nextCursor, int skipped) {}
    private final Share share;
    private final Map<String, Scan> pending = new LinkedHashMap<>();

    SearchService(Share share) { this.share = share; }

    Page start(String path, String name, String type, long minBytes) throws IOException {
        name = name.strip().toLowerCase(Locale.ROOT);
        type = type.strip().toLowerCase(Locale.ROOT).replaceFirst("^[.]", "");
        if ((name.isEmpty() && type.isEmpty() && minBytes == 0) || minBytes < 0)
            throw new ResponseStatusException(BAD_REQUEST);
        boolean global = share.virtualRoot(path);
        if (!global) share.resolve(path, true);
        return read(new Scan(global ? share.rootNames() : List.of(path), global, name, type, minBytes));
    }

    Page next(String cursor) throws IOException {
        Scan scan;
        synchronized (pending) { scan = pending.remove(cursor); }
        if (scan == null) throw new ResponseStatusException(GONE);
        return read(scan);
    }

    // A random, single-use cursor owns one independent walk. Never hold the map lock during a scan.
    private Page read(Scan scan) throws IOException {
        List<Share.Entry> items = new ArrayList<>();
        try {
            for (int budget = 2000; budget > 0 && items.size() < 100; budget--) {
                if (scan.stream == null && scan.directories.isEmpty()) {
                    return new Page(items, null, scan.skipped);
                }
                scan.step(items);
            }
            String cursor = UUID.randomUUID().toString();
            scan.expires = System.nanoTime() + TimeUnit.MINUTES.toNanos(5);
            synchronized (pending) {
                if (pending.size() >= 16) pending.remove(pending.keySet().iterator().next()).close();
                pending.put(cursor, scan);
            }
            return new Page(items, cursor, scan.skipped);
        } catch (RuntimeException | IOException e) {
            scan.close();
            throw e;
        }
    }

    @Scheduled(fixedDelay = 30000)
    void expire() {
        synchronized (pending) {
            pending.values().removeIf(scan -> {
                if (System.nanoTime() < scan.expires) return false;
                scan.close();
                return true;
            });
        }
    }

    @PreDestroy
    void close() {
        synchronized (pending) {
            pending.values().forEach(Scan::close);
            pending.clear();
        }
    }

    private final class Scan {
        final Deque<String> directories = new ArrayDeque<>();
        final boolean global;
        Share.Location current;
        final String name, suffix;
        final long minBytes;
        DirectoryStream<Path> stream;
        Iterator<Path> files;
        long expires;
        int skipped;

        Scan(List<String> starts, boolean global, String name, String type, long minBytes) {
            directories.addAll(starts);
            this.global = global;
            this.name = name;
            this.suffix = type.isEmpty() ? "" : "." + type;
            this.minBytes = minBytes;
        }

        void step(List<Share.Entry> items) throws IOException {
            if (stream == null) {
                String dir = directories.removeFirst();
                try {
                    current = share.resolve(dir, true);
                    stream = Files.newDirectoryStream(current.path());
                    files = stream.iterator();
                } catch (IOException | ResponseStatusException e) {
                    skipped++;
                }
                return;
            }
            try {
                if (!files.hasNext()) {
                    close();
                    return;
                }
                Path file = files.next();
                var attrs = share.attributes(file);
                if (!share.safe(current.mount(), file, attrs)) return;
                if (attrs.isDirectory()) {
                    // Each named root is already queued for global search, including nested shares.
                    if (!global || !share.isRoot(file)) directories.addLast(current.childPath(file));
                } else {
                    String lower = file.getFileName().toString().toLowerCase(Locale.ROOT);
                    if (lower.contains(name) && lower.endsWith(suffix) && attrs.size() >= minBytes)
                        items.add(share.entry(current, file, attrs));
                }
            } catch (DirectoryIteratorException e) {
                skipped++;
                close();
            } catch (IOException e) {
                skipped++;
            }
        }

        void close() {
            if (stream != null) {
                try { stream.close(); } catch (IOException ignored) {}
                stream = null;
                files = null;
            }
        }
    }
}
