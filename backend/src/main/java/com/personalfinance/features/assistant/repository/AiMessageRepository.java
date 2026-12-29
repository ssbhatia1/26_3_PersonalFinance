package com.personalfinance.features.assistant.repository;

import com.personalfinance.features.assistant.entity.AiMessageEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

public interface AiMessageRepository extends JpaRepository<AiMessageEntity, String> {
    List<AiMessageEntity> findAllByConversationIdAndOwnerIdOrderByCreatedAtAsc(String conversationId, String ownerId);
}
