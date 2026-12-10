package com.personalfinance.features.accounts.service;

import com.personalfinance.features.accounts.dto.*;

import java.util.List;

public interface AccountService {

    AccountResponseDto create(AccountRequestDto request);

    AccountResponseDto getById(Long id);

    List<AccountResponseDto> getAll();

    AccountResponseDto update(Long id,
                              AccountRequestDto request);

    void delete(Long id);
}