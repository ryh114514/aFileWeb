package ryh.thesrcfinder;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.system.ApplicationHome;
import org.springframework.stereotype.Component;
import org.springframework.web.server.ResponseStatusException;

import java.io.File;
import java.io.IOException;
import java.net.URI;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.*;

import static java.nio.file.LinkOption.NOFOLLOW_LINKS;
import static org.springframework.http.HttpStatus.*;

@Component
final class Share {
    record Root(String name, String path) {}
    record Config(String root, List<Root> roots, String downloadPrefix, boolean discovery,
                  int publicPort, String serverId) {}
    record Entry(String name, String path, boolean directory, long size, long modified, String url) {}
    record Mount(String name, Path root) {}
    record Location(Mount mount, Path path) {
        String childPath(Path child) {
            String relative = mount.root().relativize(child).toString().replace('\\', '/');
            return mount.name().isEmpty() ? relative : mount.name() + "/" + relative;
        }
    }

    final Config config;
    private final Map<String, Mount> mounts = new LinkedHashMap<>();
    private final Set<Path> roots = new HashSet<>();
    private final Path configFile;
    private final Path deployment;
    private final String prefix;

    Share(ObjectMapper mapper, @Value("${share.config:config/share.json}") String file) throws IOException {
        configFile = Path.of(file).toRealPath();
        File source = new ApplicationHome(Share.class).getSource();
        deployment = source != null && source.isFile() ? source.toPath().toRealPath().getParent() : null;
        config = mapper.readValue(configFile.toFile(), Config.class);
        if ((config.root() == null) == (config.roots() == null))
            throw new IOException("share.json: set exactly one of root or roots");
        if (config.roots() == null) {
            addMount("", config.root());
        } else {
            if (config.roots().isEmpty()) throw new IOException("share.json: roots must not be empty");
            for (Root item : config.roots()) {
                if (item == null || !validPart(item.name()) || !item.name().equals(item.name().strip()))
                    throw new IOException("share.json: invalid share name");
                addMount(item.name(), item.path());
            }
        }
        if (config.serverId() == null || !config.serverId().matches("[a-zA-Z0-9_-]{8,64}")
                || config.publicPort() < 1 || config.publicPort() > 65535)
            throw new IOException("share.json: invalid serverId or publicPort");
        String base = config.downloadPrefix() == null ? "" : config.downloadPrefix().strip();
        if (!base.isEmpty()) {
            URI uri = URI.create(base);
            if (uri.getHost() == null || !("http".equals(uri.getScheme()) || "https".equals(uri.getScheme()))
                    || uri.getRawQuery() != null || uri.getRawFragment() != null || uri.getUserInfo() != null)
                throw new IOException("share.json: invalid downloadPrefix");
            if (!base.endsWith("/")) base += "/";
        }
        prefix = base + "files/content?path=";
    }

    private void addMount(String name, String raw) throws IOException {
        if (raw == null || raw.isBlank() || !Path.of(raw).isAbsolute())
            throw new IOException("share.json: expected absolute directory for " + name);
        Path root = Path.of(raw).toRealPath();
        if (!Files.isDirectory(root) || !Files.isReadable(root) || isPrivate(root))
            throw new IOException("share.json: not a shareable directory: " + root);
        if (!roots.add(root) || mounts.putIfAbsent(name.toLowerCase(Locale.ROOT), new Mount(name, root)) != null)
            throw new IOException("share.json: duplicate share name or directory: " + name);
    }

    private boolean isPrivate(Path path) {
        return path.equals(configFile) || (deployment != null && path.startsWith(deployment));
    }

    private static boolean validPart(String part) {
        return part != null && !part.isBlank() && !part.equals(".") && !part.equals("..")
                && !part.contains("/") && !part.contains("\\") && !part.contains(":")
                && !part.endsWith(".") && !part.endsWith(" ") && part.chars().noneMatch(Character::isISOControl);
    }

    boolean virtualRoot(String path) {
        return config.roots() != null && path.isEmpty();
    }

    List<Entry> rootEntries() {
        return mounts.values().stream().map(m -> new Entry(m.name(), m.name(), true, 0,
                m.root().toFile().lastModified(), null)).toList();
    }

    List<String> rootNames() {
        return mounts.values().stream().map(Mount::name).toList();
    }

    boolean isRoot(Path dir) {
        return roots.contains(dir);
    }

    Location resolve(String relative, boolean directory) throws IOException {
        if (virtualRoot(relative)) throw new ResponseStatusException(NOT_FOUND);
        String[] parts = relative.isEmpty() ? new String[0] : relative.split("/", -1);
        for (String part : parts) {
            if (!validPart(part)) throw new ResponseStatusException(BAD_REQUEST);
        }
        boolean named = config.roots() != null;
        Mount mount = mounts.get(named ? parts[0].toLowerCase(Locale.ROOT) : "");
        if (mount == null) throw new ResponseStatusException(NOT_FOUND);
        Path path = mount.root();
        for (int i = named ? 1 : 0; i < parts.length; i++) {
            path = path.resolve(parts[i]);
            if (!safe(mount, path, attributes(path))) throw new ResponseStatusException(FORBIDDEN);
        }
        Path real = path.toRealPath();
        if (!real.startsWith(mount.root()) || isPrivate(real)) throw new ResponseStatusException(FORBIDDEN);
        BasicFileAttributes attrs = attributes(real);
        if (directory ? !attrs.isDirectory() : !attrs.isRegularFile()) throw new ResponseStatusException(NOT_FOUND);
        return new Location(mount, real);
    }

    BasicFileAttributes attributes(Path path) throws IOException {
        return Files.readAttributes(path, BasicFileAttributes.class, NOFOLLOW_LINKS);
    }

    boolean safe(Mount mount, Path path, BasicFileAttributes attrs) throws IOException {
        if (attrs.isSymbolicLink() || attrs.isOther() || isPrivate(path)) return false;
        if (!attrs.isDirectory()) return attrs.isRegularFile();
        Path real = path.toRealPath();
        return real.startsWith(mount.root()) && !isPrivate(real);
    }

    Entry entry(Location parent, Path child, BasicFileAttributes attrs) {
        String relative = parent.childPath(child);
        return new Entry(child.getFileName().toString(), relative, attrs.isDirectory(),
                attrs.isDirectory() ? 0 : attrs.size(), attrs.lastModifiedTime().toMillis(),
                attrs.isDirectory() ? null : prefix + URLEncoder.encode(relative, StandardCharsets.UTF_8));
    }
}
