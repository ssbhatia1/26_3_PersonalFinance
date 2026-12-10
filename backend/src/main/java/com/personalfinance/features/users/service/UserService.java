package com.personalfinance.features.users.service;

import com.personalfinance.features.users.dto.UserRequestDto;
import com.personalfinance.features.users.dto.UserResponseDto;

import java.util.List;

public interface UserService {

    UserResponseDto create(UserRequestDto request);

    UserResponseDto getById(Long id);

    List<UserResponseDto> getAll();

    UserResponseDto update(
            Long id,
            UserRequestDto request);

    void delete(Long id);
}