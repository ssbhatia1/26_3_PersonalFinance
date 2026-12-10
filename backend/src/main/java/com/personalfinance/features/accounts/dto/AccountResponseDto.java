package com.personalfinance.features.accounts.dto;

import lombok.Builder;
import lombok.Data;

import java.math.BigDecimal;

@Data
@Builder
public class AccountResponseDto {

    private Long id;
    private String accountName;
    private String accountType;
    private BigDecimal balance;
    private String description;
}
