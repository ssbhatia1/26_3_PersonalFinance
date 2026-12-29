package com.personalfinance.features.assistant.repository;

import com.personalfinance.features.assistant.entity.AiConversationEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface AiConversationRepository extends JpaRepository<AiConversationEntity, String> {
    List<AiConversationEntity> findAllByOwnerIdAndDeletedAtIsNullOrderByUpdatedAtDesc(String ownerId);
    Optional<AiConversationEntity> findByIdAndOwnerIdAndDeletedAtIsNull(String id, String ownerId);
}
