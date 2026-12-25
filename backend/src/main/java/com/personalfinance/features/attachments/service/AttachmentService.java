package com.personalfinance.features.attachments.service;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.attachments.dto.AttachmentResponse;
import com.personalfinance.features.attachments.entity.AttachmentEntity;
import com.personalfinance.features.attachments.repository.AttachmentRepository;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Instant;
import java.util.HexFormat;
import java.util.List;
import java.util.Locale;
import java.util.UUID;

@Service
public class AttachmentService {
    private static final long DEFAULT_MAX_SIZE = 10 * 1024 * 1024;

    private final AttachmentRepository attachments;
    private final TransactionRepository transactions;
    private final AccountRepository accounts;
    private final AttachmentStorage storage;
    private final long maxSize;

    public AttachmentService(
            AttachmentRepository attachments,
            TransactionRepository transactions,
            AccountRepository accounts,
            AttachmentStorage storage,
            @Value("${app.attachments.max-size-bytes:10485760}") long maxSize) {
        this.attachments = attachments;
        this.transactions = transactions;
        this.accounts = accounts;
        this.storage = storage;
        this.maxSize = maxSize > 0 ? maxSize : DEFAULT_MAX_SIZE;
    }

    @Transactional
    public AttachmentResponse upload(
            String ownerId,
            String transactionId,
            String accountId,
            MultipartFile file) {
        if (ownerId == null || ownerId.isBlank()) {
            throw new IllegalArgumentException("An authenticated owner is required.");
        }
        if ((transactionId == null) == (accountId == null)) {
            throw new IllegalArgumentException("Attach a file to exactly one transaction or account.");
        }
        verifyParent(ownerId, transactionId, accountId);
        if (file == null || file.isEmpty()) {
            throw new IllegalArgumentException("Attachment file is empty.");
        }
        if (file.getSize() > maxSize) {
            throw new IllegalArgumentException("Attachment exceeds the maximum permitted file size.");
        }

        byte[] content;
        try {
            content = file.getBytes();
        } catch (IOException ex) {
            throw new IllegalArgumentException("Attachment file could not be read.", ex);
        }
        String contentType = validateContent(file.getOriginalFilename(), file.getContentType(), content);
        String fileName = safeFileName(file.getOriginalFilename());
        String id = UUID.randomUUID().toString();
        byte[] checksum = sha256(content);
        String storageRef;
        try {
            storageRef = storage.write(ownerId, id, content);
        } catch (IOException ex) {
            throw new IllegalStateException("Attachment could not be stored.", ex);
        }

        AttachmentEntity entity = new AttachmentEntity(
                id, ownerId, transactionId, accountId, fileName, contentType, content.length, storageRef, checksum);
        try {
            return response(attachments.saveAndFlush(entity));
        } catch (RuntimeException ex) {
            try {
                storage.delete(storageRef);
            } catch (IOException cleanupFailure) {
                ex.addSuppressed(cleanupFailure);
            }
            throw ex;
        }
    }

    @Transactional(readOnly = true)
    public List<AttachmentResponse> list(String ownerId) {
        return attachments.findAllByOwnerIdAndDeletedAtIsNullOrderByUploadedAtDescIdDesc(ownerId)
                .stream().map(AttachmentService::response).toList();
    }

    @Transactional(readOnly = true)
    public AttachmentContent download(String ownerId, String id) {
        AttachmentEntity entity = findOwned(ownerId, id);
        try {
            byte[] content = storage.read(entity.getStorageRef());
            if (content.length != entity.getFileSize()
                    || !MessageDigest.isEqual(sha256(content), entity.getChecksumSha256())) {
                throw new IllegalStateException("Stored attachment content failed integrity verification.");
            }
            return new AttachmentContent(response(entity), content);
        } catch (IOException ex) {
            throw new IllegalStateException("Stored attachment content is unavailable.", ex);
        }
    }

    @Transactional
    public void delete(String ownerId, String id) {
        AttachmentEntity entity = findOwned(ownerId, id);
        try {
            storage.delete(entity.getStorageRef());
        } catch (IOException ex) {
            throw new IllegalStateException("Attachment content could not be deleted.", ex);
        }
        attachments.delete(entity);
    }

    private void verifyParent(String ownerId, String transactionId, String accountId) {
        if (transactionId != null
                && transactions.findByIdAndOwnerIdAndDeletedAtIsNull(transactionId, ownerId).isEmpty()) {
            throw new ResourceNotFoundException("Transaction not found.");
        }
        if (accountId != null
                && accounts.findByIdAndOwnerIdAndDeletedAtIsNull(accountId, ownerId).isEmpty()) {
            throw new ResourceNotFoundException("Account not found.");
        }
    }

    private AttachmentEntity findOwned(String ownerId, String id) {
        return attachments.findByIdAndOwnerIdAndDeletedAtIsNull(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Attachment not found."));
    }

    private static String safeFileName(String original) {
        if (original == null || original.isBlank()) {
            throw new IllegalArgumentException("Attachment filename is required.");
        }
        String name = original.replace('\\', '/');
        name = name.substring(name.lastIndexOf('/') + 1).trim();
        if (name.isEmpty() || name.length() > 255 || name.chars().anyMatch(Character::isISOControl)) {
            throw new IllegalArgumentException("Attachment filename is invalid.");
        }
        return name;
    }

    private static String validateContent(String originalName, String declaredType, byte[] bytes) {
        String fileName = safeFileName(originalName);
        String extension = fileName.substring(fileName.lastIndexOf('.') + 1).toLowerCase(Locale.ROOT);
        String detectedType;
        if (startsWith(bytes, "%PDF-".getBytes(StandardCharsets.US_ASCII))) {
            detectedType = "application/pdf";
        } else if (bytes.length >= 8 && bytes[0] == (byte) 0x89 && bytes[1] == 'P'
                && bytes[2] == 'N' && bytes[3] == 'G' && bytes[4] == 0x0D && bytes[5] == 0x0A
                && bytes[6] == 0x1A && bytes[7] == 0x0A) {
            detectedType = "image/png";
        } else if (bytes.length >= 3 && bytes[0] == (byte) 0xFF
                && bytes[1] == (byte) 0xD8 && bytes[2] == (byte) 0xFF) {
            detectedType = "image/jpeg";
        } else {
            validateText(bytes);
            detectedType = "text/plain";
        }
        boolean matchingExtension = switch (detectedType) {
            case "application/pdf" -> extension.equals("pdf");
            case "image/png" -> extension.equals("png");
            case "image/jpeg" -> extension.equals("jpg") || extension.equals("jpeg");
            default -> extension.equals("txt");
        };
        if (!matchingExtension) {
            throw new IllegalArgumentException("Attachment filename extension does not match its content.");
        }
        String supplied = declaredType == null ? "" : declaredType.split(";", 2)[0].trim().toLowerCase(Locale.ROOT);
        if (!supplied.isEmpty() && !supplied.equals("application/octet-stream") && !supplied.equals(detectedType)) {
            throw new IllegalArgumentException("Attachment content type does not match its content.");
        }
        return detectedType;
    }

    private static void validateText(byte[] bytes) {
        for (byte value : bytes) {
            if (value == 0) {
                throw new IllegalArgumentException("Attachment content type is not supported.");
            }
        }
        try {
            StandardCharsets.UTF_8.newDecoder()
                    .onMalformedInput(CodingErrorAction.REPORT)
                    .onUnmappableCharacter(CodingErrorAction.REPORT)
                    .decode(ByteBuffer.wrap(bytes));
        } catch (CharacterCodingException ex) {
            throw new IllegalArgumentException("Attachment content type is not supported.", ex);
        }
    }

    private static boolean startsWith(byte[] value, byte[] prefix) {
        if (value.length < prefix.length) return false;
        for (int index = 0; index < prefix.length; index++) {
            if (value[index] != prefix[index]) return false;
        }
        return true;
    }

    private static byte[] sha256(byte[] content) {
        try {
            return MessageDigest.getInstance("SHA-256").digest(content);
        } catch (NoSuchAlgorithmException ex) {
            throw new IllegalStateException("SHA-256 is unavailable.", ex);
        }
    }

    private static AttachmentResponse response(AttachmentEntity entity) {
        return new AttachmentResponse(
                entity.getId(),
                entity.getTransactionId(),
                entity.getAccountId(),
                entity.getFileName(),
                entity.getContentType(),
                entity.getFileSize(),
                HexFormat.of().formatHex(entity.getChecksumSha256()),
                entity.getUploadedAt());
    }

    public record AttachmentContent(AttachmentResponse metadata, byte[] content) {
        public AttachmentContent {
            content = content.clone();
        }

        @Override
        public byte[] content() {
            return content.clone();
        }
    }
}
