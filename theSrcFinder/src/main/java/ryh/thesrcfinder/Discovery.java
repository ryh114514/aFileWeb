package ryh.thesrcfinder;

import jakarta.annotation.PreDestroy;
import org.slf4j.LoggerFactory;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

import java.io.IOException;
import java.net.*;
import java.nio.charset.StandardCharsets;

@Component
final class Discovery {
    private final Share.Config config;
    private DatagramSocket socket;

    Discovery(Share share) { config = share.config; }

    @EventListener(ApplicationReadyEvent.class)
    void start() {
        if (!config.discovery()) return;
        try {
            socket = new DatagramSocket(11453, InetAddress.getByName("0.0.0.0"));
            Thread thread = new Thread(this::listen, "file-browser-discovery");
            thread.setDaemon(true);
            thread.start();
        } catch (IOException e) {
            LoggerFactory.getLogger(getClass()).warn("LAN discovery unavailable, use manual address", e);
        }
    }

    private void listen() {
        byte[] buffer = new byte[128];
        byte[] reply = ("Finder/2 " + config.serverId() + " " + config.publicPort())
                .getBytes(StandardCharsets.US_ASCII);
        while (!socket.isClosed()) {
            try {
                DatagramPacket packet = new DatagramPacket(buffer, buffer.length);
                socket.receive(packet);
                InetAddress from = packet.getAddress();
                if (!(from.isSiteLocalAddress() || from.isLoopbackAddress())) continue;
                String message = new String(buffer, 0, packet.getLength(), StandardCharsets.US_ASCII);
                if (message.equals("Finder/2 discover"))
                    socket.send(new DatagramPacket(reply, reply.length, packet.getSocketAddress()));
            } catch (IOException e) {
                if (!socket.isClosed()) LoggerFactory.getLogger(getClass()).warn("Discovery I/O error", e);
            }
        }
    }

    @PreDestroy
    void stop() {
        if (socket != null) socket.close();
    }
}
