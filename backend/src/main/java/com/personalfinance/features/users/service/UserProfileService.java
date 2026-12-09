package com.personalfinance.features.users.service;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.users.dto.UpdateProfileRequest;
import com.personalfinance.features.users.dto.UserProfileResponse;
import com.personalfinance.features.users.entity.UserEntity;
import com.personalfinance.features.users.repository.UserRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
public class UserProfileService {
    private final UserRepository userRepository;
    private final AuditLogService auditLogService;

    public UserProfileService(UserRepository userRepository, AuditLogService auditLogService) {
        this.userRepository = userRepository;
        this.auditLogService = auditLogService;
    }

    @Transactional(readOnly = true)
    public UserProfileResponse get(String ownerId) {
        return toResponse(findUser(ownerId));
    }

    @Transactional
    public UserProfileResponse update(String ownerId, UpdateProfileRequest request) {
        UserEntity user = findUser(ownerId);
        user.setFullName(request.fullName().trim());
        auditLogService.record(ownerId, null, "user", ownerId, "profile_update");
        return toResponse(user);
    }

    private UserEntity findUser(String id) {
        return userRepository.findByIdAndDeletedAtIsNull(id)
                .orElseThrow(() -> new ResourceNotFoundException("User profile not found"));
    }

    private static UserProfileResponse toResponse(UserEntity user) {
        return new UserProfileResponse(user.getId(), user.getEmail(), user.getFullName(), user.getCreatedAt());
    }
}
