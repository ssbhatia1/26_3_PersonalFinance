package com.personalfinance.common.idempotency;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.common.exception.IdempotencyKeyReuseException;
import org.springframework.stereotype.Service;

import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.function.Supplier;

@Service
public class RestCreateIdempotencyService {
    private final IdempotencyReceiptRepository receipts;
    private final ObjectMapper mapper;

    public RestCreateIdempotencyService(IdempotencyReceiptRepository receipts, ObjectMapper mapper) {
        this.receipts = receipts;
        this.mapper = mapper;
    }

    public <T> T execute(String ownerId, String operation, String key, Object request,
                         Class<T> responseType, Supplier<T> create) {
        if (key == null) return create.get();
        validateKey(key);
        byte[] hash = hash(operation, request);
        receipts.lock(ownerId, operation, key);
        var existing = receipts.find(ownerId, operation, key);
        if (existing.isPresent()) {
            var receipt = existing.get();
            if (!MessageDigest.isEqual(hash, receipt.requestHash())) {
                throw new IdempotencyKeyReuseException();
            }
            try {
                return mapper.readValue(receipt.responseJson(), responseType);
            } catch (Exception ex) {
                throw new IllegalStateException("Stored idempotency response is invalid", ex);
            }
        }
        T response = create.get();
        try {
            receipts.save(ownerId, operation, key, hash, 201, mapper.writeValueAsString(response));
        } catch (Exception ex) {
            throw new IllegalStateException("Could not store idempotency response", ex);
        }
        return response;
    }

    private byte[] hash(String operation, Object request) {
        try {
            var digest = MessageDigest.getInstance("SHA-256");
            digest.update(operation.getBytes(java.nio.charset.StandardCharsets.UTF_8));
            digest.update((byte) 0);
            digest.update(mapper.writeValueAsBytes(request));
            return digest.digest();
        } catch (NoSuchAlgorithmException ex) {
            throw new IllegalStateException("SHA-256 is unavailable", ex);
        } catch (Exception ex) {
            throw new IllegalStateException("Could not fingerprint create request", ex);
        }
    }

    private static void validateKey(String key) {
        if (key.isBlank() || key.length() > 128) {
            throw new IllegalArgumentException("Idempotency-Key must contain 1 to 128 characters");
        }
    }
}
