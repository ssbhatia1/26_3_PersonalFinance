package com.personalfinance.features.authentication.service;

import com.nimbusds.jose.jwk.source.ImmutableSecret;
import com.personalfinance.common.config.JwtSecurityProperties;
import com.personalfinance.common.exception.AuthenticationFailureException;
import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.RefreshTokenReuseException;
import com.personalfinance.features.authentication.dto.AuthResponse;
import com.personalfinance.features.authentication.dto.DeviceRequest;
import com.personalfinance.features.authentication.dto.LoginRequest;
import com.personalfinance.features.authentication.dto.RefreshRequest;
import com.personalfinance.features.authentication.dto.RegisterRequest;
import com.personalfinance.features.authentication.entity.DeviceEntity;
import com.personalfinance.features.authentication.entity.RefreshTokenEntity;
import com.personalfinance.features.authentication.repository.DeviceRepository;
import com.personalfinance.features.authentication.repository.RefreshTokenRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.users.entity.UserEntity;
import com.personalfinance.features.users.repository.UserRepository;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.JwtClaimsSet;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtEncoderParameters;
import org.springframework.security.oauth2.jwt.JwsHeader;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Instant;
import java.util.Base64;
import java.util.HexFormat;
import java.util.Locale;
import java.util.UUID;

@Service
public class AuthenticationService {
    private static final String ISSUER = "personal-finance-api";
    private final UserRepository userRepository;
    private final DeviceRepository deviceRepository;
    private final RefreshTokenRepository refreshTokenRepository;
    private final PasswordEncoder passwordEncoder;
    private final JwtEncoder jwtEncoder;
    private final JwtSecurityProperties properties;
    private final AuditLogService auditLogService;
    private final SecureRandom secureRandom = new SecureRandom();

    public AuthenticationService(
            UserRepository userRepository,
            DeviceRepository deviceRepository,
            RefreshTokenRepository refreshTokenRepository,
            PasswordEncoder passwordEncoder,
            JwtEncoder jwtEncoder,
            JwtSecurityProperties properties,
            AuditLogService auditLogService
    ) {
        this.userRepository = userRepository;
        this.deviceRepository = deviceRepository;
        this.refreshTokenRepository = refreshTokenRepository;
        this.passwordEncoder = passwordEncoder;
        this.jwtEncoder = jwtEncoder;
        this.properties = properties;
        this.auditLogService = auditLogService;
    }

    @Transactional
    public AuthResponse register(RegisterRequest request) {
        String email = normalizeEmail(request.email());
        if (userRepository.existsByEmailIgnoreCase(email)) {
            throw new ConflictException("An account already exists for this email");
        }
        UserEntity user = userRepository.save(new UserEntity(
                UUID.randomUUID().toString(), email, request.fullName().trim(),
                passwordEncoder.encode(request.password())));
        String username = request.username() == null || request.username().isBlank()
                ? "user_" + user.getId().substring(0, 12)
                : request.username().trim().toLowerCase(Locale.ROOT);
        if (userRepository.existsByUsernameIgnoreCaseAndIdNot(username, user.getId())) {
            throw new ConflictException("Username is already in use");
        }
        user.setUsername(username);
        DeviceEntity device = registerOrUpdateDevice(user.getId(), request.device());
        auditLogService.record(user.getId(), device.getId(), "user", user.getId(), "register");
        return createSession(user, device, UUID.randomUUID().toString());
    }

    @Transactional
    public AuthResponse login(LoginRequest request) {
        UserEntity user = userRepository.findByEmailIgnoreCaseAndDeletedAtIsNull(normalizeEmail(request.email()))
                .orElseThrow(AuthenticationFailureException::new);
        if (!"active".equals(user.getStatus())
                || user.getPasswordHash() == null
                || !passwordEncoder.matches(request.password(), user.getPasswordHash())) {
            throw new AuthenticationFailureException();
        }
        DeviceEntity device = registerOrUpdateDevice(user.getId(), request.device());
        auditLogService.record(user.getId(), device.getId(), "user", user.getId(), "login");
        return createSession(user, device, UUID.randomUUID().toString());
    }

    @Transactional(noRollbackFor = RefreshTokenReuseException.class)
    public AuthResponse refresh(RefreshRequest request) {
        String submittedHash = sha256(request.refreshToken());
        RefreshTokenEntity oldToken = refreshTokenRepository.findByTokenHashForUpdate(submittedHash)
                .orElseThrow(AuthenticationFailureException::new);
        if (oldToken.getRevokedAt() != null) {
            refreshTokenRepository.findAllByFamilyIdAndRevokedAtIsNull(oldToken.getFamilyId())
                    .forEach(RefreshTokenEntity::revoke);
            auditLogService.record(oldToken.getOwnerId(), oldToken.getDeviceId(),
                    "refresh_token", oldToken.getFamilyId(), "reuse_detected");
            throw new RefreshTokenReuseException();
        }
        Instant now = Instant.now();
        if (!oldToken.getExpiresAt().isAfter(now)) {
            oldToken.revoke();
            throw new AuthenticationFailureException();
        }
        UserEntity user = userRepository.findByIdAndDeletedAtIsNull(oldToken.getOwnerId())
                .filter(candidate -> "active".equals(candidate.getStatus()))
                .orElseThrow(AuthenticationFailureException::new);
        DeviceEntity device = deviceRepository.findByIdAndOwnerId(oldToken.getDeviceId(), user.getId())
                .filter(candidate -> candidate.getRevokedAt() == null)
                .orElseThrow(AuthenticationFailureException::new);
        device.updateLastSeen();
        String nextRefreshToken = newRefreshToken();
        String nextHash = sha256(nextRefreshToken);
        oldToken.rotate(nextHash);
        auditLogService.record(user.getId(), device.getId(), "refresh_token", oldToken.getFamilyId(), "rotate");
        refreshTokenRepository.save(new RefreshTokenEntity(
                UUID.randomUUID().toString(), user.getId(), device.getId(), oldToken.getFamilyId(),
                nextHash, now.plus(properties.refreshTokenTtl())));
        return createResponse(user, nextRefreshToken, now);
    }

    @Transactional
    public void logout(String ownerId, RefreshRequest request) {
        refreshTokenRepository.findByTokenHash(sha256(request.refreshToken()))
                .filter(token -> token.getOwnerId().equals(ownerId) && token.getRevokedAt() == null)
                .ifPresent(token -> {
                    token.revoke();
                    auditLogService.record(ownerId, token.getDeviceId(), "refresh_token",
                            token.getFamilyId(), "logout");
                });
    }

    private DeviceEntity registerOrUpdateDevice(String ownerId, DeviceRequest request) {
        return deviceRepository.findById(request.deviceId()).map(existing -> {
            if (!existing.getOwnerId().equals(ownerId)) {
                throw new ConflictException("Device is already registered to another account");
            }
            if (existing.getRevokedAt() != null) {
                throw new ConflictException("Revoked device cannot be reactivated");
            }
            existing.updateLastSeen();
            return existing;
        }).orElseGet(() -> deviceRepository.save(new DeviceEntity(
                request.deviceId(), ownerId, request.platform(), request.displayName())));
    }

    private AuthResponse createSession(UserEntity user, DeviceEntity device, String familyId) {
        Instant now = Instant.now();
        String refreshToken = newRefreshToken();
        refreshTokenRepository.save(new RefreshTokenEntity(
                UUID.randomUUID().toString(), user.getId(), device.getId(), familyId,
                sha256(refreshToken), now.plus(properties.refreshTokenTtl())));
        return createResponse(user, refreshToken, now);
    }

    private AuthResponse createResponse(UserEntity user, String refreshToken, Instant now) {
        Instant expiresAt = now.plus(properties.accessTokenTtl());
        JwtClaimsSet claims = JwtClaimsSet.builder()
                .issuer(ISSUER)
                .subject(user.getId())
                .issuedAt(now)
                .expiresAt(expiresAt)
                .id(UUID.randomUUID().toString())
                .claim("email", user.getEmail())
                .build();
        String accessToken = jwtEncoder.encode(JwtEncoderParameters.from(
                JwsHeader.with(MacAlgorithm.HS256).build(), claims)).getTokenValue();
        return new AuthResponse(accessToken, refreshToken, "Bearer", expiresAt,
                new AuthResponse.UserSummary(user.getId(), user.getEmail(), user.getFullName()));
    }

    private String newRefreshToken() {
        byte[] bytes = new byte[32];
        secureRandom.nextBytes(bytes);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    private static String sha256(String value) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256")
                    .digest(value.getBytes(StandardCharsets.UTF_8)));
        } catch (java.security.NoSuchAlgorithmException exception) {
            throw new IllegalStateException("SHA-256 is required by the Java runtime", exception);
        }
    }

    private static String normalizeEmail(String email) {
        return email.trim().toLowerCase(Locale.ROOT);
    }
}
