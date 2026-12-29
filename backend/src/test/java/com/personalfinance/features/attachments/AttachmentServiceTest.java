package com.personalfinance.features.attachments;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.attachments.entity.AttachmentEntity;
import com.personalfinance.features.attachments.repository.AttachmentRepository;
import com.personalfinance.features.attachments.service.AttachmentService;
import com.personalfinance.features.attachments.service.AttachmentStorage;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.mock.web.MockMultipartFile;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class AttachmentServiceTest {
    @TempDir
    Path storageDirectory;

    private AttachmentRepository attachmentRepository;
    private TransactionRepository transactionRepository;
    private AccountRepository accountRepository;
    private AttachmentService service;

    @BeforeEach
    void setUp() {
        attachmentRepository = mock(AttachmentRepository.class);
        transactionRepository = mock(TransactionRepository.class);
        accountRepository = mock(AccountRepository.class);
        service = new AttachmentService(
                attachmentRepository,
                transactionRepository,
                accountRepository,
                new AttachmentStorage(storageDirectory.toString()),
                1024);
    }

    @Test
    void uploadDownloadAndDeleteKeepPrivateContentAndMetadataConsistent() throws Exception {
        String owner = "owner-1";
        String transactionId = "tx-1";
        byte[] content = "%PDF-1.7\nreceipt".getBytes();
        when(transactionRepository.findByIdAndOwnerIdAndDeletedAtIsNull(transactionId, owner))
                .thenReturn(Optional.of(mock(TransactionEntity.class)));
        when(attachmentRepository.saveAndFlush(any())).thenAnswer(call -> call.getArgument(0));

        var response = service.upload(
                owner,
                transactionId,
                null,
                new MockMultipartFile("file", "../receipt.pdf", "application/pdf", content));

        assertEquals("receipt.pdf", response.fileName());
        assertEquals(transactionId, response.transactionId());
        assertEquals(content.length, response.fileSize());
        var captor = org.mockito.ArgumentCaptor.forClass(AttachmentEntity.class);
        verify(attachmentRepository).saveAndFlush(captor.capture());
        AttachmentEntity saved = captor.getValue();
        Path storedFile = storageDirectory.resolve(saved.getStorageRef());
        assertTrue(Files.exists(storedFile));
        when(attachmentRepository.findByIdAndOwnerIdAndDeletedAtIsNull(response.id(), owner))
                .thenReturn(Optional.of(saved));
        var downloaded = service.download(owner, response.id());
        assertArrayEquals(content, downloaded.content());

        service.delete(owner, response.id());
        verify(attachmentRepository).delete(saved);
        assertFalse(Files.exists(storedFile));
        verify(attachmentRepository, never()).findByIdAndOwnerIdAndDeletedAtIsNull(response.id(), "other-owner");
    }

    @Test
    void uploadRejectsForeignParentAndUnsupportedOrOversizedContent() {
        when(transactionRepository.findByIdAndOwnerIdAndDeletedAtIsNull("foreign-tx", "owner-1"))
                .thenReturn(Optional.empty());
        assertThrows(ResourceNotFoundException.class, () -> service.upload(
                "owner-1",
                "foreign-tx",
                null,
                new MockMultipartFile("file", "receipt.pdf", "application/pdf", "%PDF-1.7".getBytes())));

        when(transactionRepository.findByIdAndOwnerIdAndDeletedAtIsNull("tx-1", "owner-1"))
                .thenReturn(Optional.of(mock(TransactionEntity.class)));
        assertThrows(IllegalArgumentException.class, () -> service.upload(
                "owner-1",
                "tx-1",
                null,
                new MockMultipartFile("file", "receipt.pdf", "image/png", "%PDF-1.7".getBytes())));
        assertThrows(IllegalArgumentException.class, () -> service.upload(
                "owner-1",
                "tx-1",
                null,
                new MockMultipartFile("file", "receipt.pdf", "application/pdf", new byte[1025])));
        verify(attachmentRepository, never()).saveAndFlush(any());
    }

    @Test
    void downloadDoesNotReturnAnotherOwnersAttachment() {
        when(attachmentRepository.findByIdAndOwnerIdAndDeletedAtIsNull("attachment-1", "other-owner"))
                .thenReturn(Optional.empty());
        assertThrows(ResourceNotFoundException.class, () -> service.download("other-owner", "attachment-1"));
    }
}
