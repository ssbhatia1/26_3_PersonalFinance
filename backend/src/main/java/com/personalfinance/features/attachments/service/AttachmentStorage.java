package com.personalfinance.features.attachments.service;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;

@Component
public class AttachmentStorage {
    private final Path root;

    public AttachmentStorage(
            @Value("${app.attachments.storage-directory:./data/attachments}") String directory) {
        root = Path.of(directory).toAbsolutePath().normalize();
    }

    public String write(String ownerId, String attachmentId, byte[] content) throws IOException {
        String reference = ownerDirectory(ownerId) + "/" + attachmentId + ".blob";
        Path target = resolve(reference);
        Files.createDirectories(target.getParent());
        Path temporary = Files.createTempFile(target.getParent(), attachmentId, ".upload");
        try {
            Files.write(temporary, content);
            try {
                Files.move(temporary, target, StandardCopyOption.ATOMIC_MOVE);
            } catch (java.nio.file.AtomicMoveNotSupportedException ex) {
                Files.move(temporary, target);
            }
        } finally {
            Files.deleteIfExists(temporary);
        }
        return reference;
    }

    public byte[] read(String reference) throws IOException {
        return Files.readAllBytes(resolve(reference));
    }

    public void delete(String reference) throws IOException {
        Files.deleteIfExists(resolve(reference));
    }

    private Path resolve(String reference) {
        Path path = root.resolve(reference).normalize();
        if (!path.startsWith(root)) {
            throw new IllegalArgumentException("Invalid attachment storage reference.");
        }
        return path;
    }

    private static String ownerDirectory(String ownerId) {
        try {
            return HexFormat.of().formatHex(
                    MessageDigest.getInstance("SHA-256").digest(ownerId.getBytes(java.nio.charset.StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException ex) {
            throw new IllegalStateException("SHA-256 is unavailable.", ex);
        }
    }
}
