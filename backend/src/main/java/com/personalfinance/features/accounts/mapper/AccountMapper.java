package com.personalfinance.features.accounts.mapper;

import com.personalfinance.features.accounts.dto.AccountRequestDto;
import com.personalfinance.features.accounts.dto.AccountResponseDto;
import com.personalfinance.features.accounts.entity.Account;

public class AccountMapper {

    private AccountMapper() {
    }

    public static Account toEntity(AccountRequestDto dto) {
        return Account.builder()
                .accountName(dto.getAccountName())
                .accountType(dto.getAccountType())
                .balance(dto.getBalance())
                .description(dto.getDescription())
                .build();
    }

    public static AccountResponseDto toDto(Account account) {
        return AccountResponseDto.builder()
                .id(account.getId())
                .accountName(account.getAccountName())
                .accountType(account.getAccountType())
                .balance(account.getBalance())
                .description(account.getDescription())
                .build();
    }
}