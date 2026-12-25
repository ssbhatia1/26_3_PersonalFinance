package com.personalfinance.features.users.service;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.features.users.dto.UpdateProfileRequest;
import com.personalfinance.features.users.dto.UserProfileResponse;
import com.personalfinance.features.users.entity.UserEntity;
import com.personalfinance.features.users.repository.UserRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.authentication.repository.RefreshTokenRepository;
import com.personalfinance.features.users.dto.ChangePasswordRequest;
import org.springframework.security.crypto.password.PasswordEncoder;
import com.fasterxml.jackson.databind.JsonNode;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
public class UserProfileService {
    private final UserRepository userRepository;
    private final AuditLogService auditLogService;
    private final PasswordEncoder passwordEncoder;
    private final RefreshTokenRepository refreshTokenRepository;

    public UserProfileService(UserRepository userRepository, AuditLogService auditLogService,
                              PasswordEncoder passwordEncoder, RefreshTokenRepository refreshTokenRepository) {
        this.userRepository = userRepository;
        this.auditLogService = auditLogService;
        this.passwordEncoder = passwordEncoder;
        this.refreshTokenRepository = refreshTokenRepository;
    }

    @Transactional
    public void changePassword(String ownerId, ChangePasswordRequest request) {
        UserEntity user = findUser(ownerId);
        if (!request.newPassword().equals(request.confirmPassword())) {
            throw new IllegalArgumentException("New password confirmation does not match");
        }
        if (user.getPasswordHash() == null || !passwordEncoder.matches(request.currentPassword(), user.getPasswordHash())) {
            throw new IllegalArgumentException("Current password is incorrect");
        }
        user.setPasswordHash(passwordEncoder.encode(request.newPassword()));
        refreshTokenRepository.findAllByOwnerIdAndRevokedAtIsNull(ownerId).forEach(token -> token.revoke());
        auditLogService.record(ownerId, null, "user", ownerId, "password_change");
    }

    @Transactional(readOnly = true)
    public UserProfileResponse get(String ownerId) {
        return toResponse(findUser(ownerId));
    }

    @Transactional
    public UserProfileResponse update(String ownerId, UpdateProfileRequest request) {
        UserEntity user = findUser(ownerId);
        String fullName = suppliedText(request.fullName(), "fullName", 200);
        String email = suppliedText(request.email(), "email", 320);
        String username = suppliedText(request.username(), "username", 64);
        if (fullName != null) user.setFullName(fullName);
        if (email != null) {
            email = email.toLowerCase(java.util.Locale.ROOT);
            if (!email.matches("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$")) throw new IllegalArgumentException("Invalid email address");
            if (!email.equalsIgnoreCase(user.getEmail()) && userRepository.existsByEmailIgnoreCaseAndIdNot(email, ownerId)) {
                throw new ConflictException("An account already exists for this email");
            }
            user.setEmail(email);
        }
        if (username != null) {
            username = username.toLowerCase(java.util.Locale.ROOT);
            if (!username.matches("[a-z0-9_.-]{3,64}")) throw new IllegalArgumentException("Invalid username");
            if (!username.equalsIgnoreCase(user.getUsername()) && userRepository.existsByUsernameIgnoreCaseAndIdNot(username, ownerId)) {
                throw new ConflictException("Username is already in use");
            }
            user.setUsername(username);
        }
        auditLogService.record(ownerId, null, "user", ownerId, "profile_update");
        return toResponse(user);
    }

    private static String suppliedText(JsonNode node, String field, int maxLength) {
        if (node == null) return null;
        if (!node.isTextual()) throw new IllegalArgumentException(field + " must be a string");
        String value = node.textValue().trim();
        if (value.isEmpty() || value.length() > maxLength) throw new IllegalArgumentException("Invalid " + field);
        return value;
    }

    private UserEntity findUser(String id) {
        return userRepository.findByIdAndDeletedAtIsNull(id)
                .orElseThrow(() -> new ResourceNotFoundException("User profile not found"));
    }

    private static UserProfileResponse toResponse(UserEntity user) {
        return new UserProfileResponse(user.getId(), user.getEmail(), user.getUsername(), user.getFullName(), user.getCreatedAt());
    }
}
