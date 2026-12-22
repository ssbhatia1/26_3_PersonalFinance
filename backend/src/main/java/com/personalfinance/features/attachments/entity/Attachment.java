package com.personalfinance.features.attachments.entity;

import lombok.*;

@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class Attachment {

    private Long id;
    private String fileName;

    private String fileType;

    private Long fileSize;

    private String filePath;
}