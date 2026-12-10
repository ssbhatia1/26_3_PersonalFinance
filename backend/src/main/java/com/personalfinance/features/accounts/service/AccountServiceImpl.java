package com.personalfinance.features.accounts.service;

import com.personalfinance.features.accounts.dto.*;
import com.personalfinance.features.accounts.entity.Account;
import com.personalfinance.features.accounts.mapper.AccountMapper;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.accounts.validation.AccountValidator;
import com.personalfinance.common.exception.ResourceNotFoundException;

import lombok.RequiredArgsConstructor;

import org.springframework.stereotype.Service;

import java.util.List;

@Service
@RequiredArgsConstructor
public class AccountServiceImpl
        implements AccountService {

    private final AccountRepository repository;
    private final AccountValidator validator;

    @Override
    public AccountResponseDto create(
            AccountRequestDto request) {

        validator.validateAccountName(
                request.getAccountName());

        Account account =
                AccountMapper.toEntity(request);

        return AccountMapper.toDto(
                repository.save(account));
    }

    @Override
    public AccountResponseDto getById(Long id) {

        Account account = repository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found: " + id));

        return AccountMapper.toDto(account);
    }

    @Override
    public List<AccountResponseDto> getAll() {

        return repository.findAll()
                .stream()
                .map(AccountMapper::toDto)
                .toList();
    }

    @Override
    public AccountResponseDto update(
            Long id,
            AccountRequestDto request) {

        Account account = repository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found: " + id));

        if (!account.getAccountName().equals(request.getAccountName())) {
            validator.validateAccountName(request.getAccountName());
        }

        account.setAccountName(
                request.getAccountName());

        account.setAccountType(
                request.getAccountType());

        account.setBalance(
                request.getBalance());

        account.setDescription(
                request.getDescription());

        return AccountMapper.toDto(
                repository.save(account));
    }

    @Override
    public void delete(Long id) {

        repository.deleteById(id);
    }
}