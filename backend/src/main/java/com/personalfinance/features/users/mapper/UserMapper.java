package com.personalfinance.features.users.mapper;

import com.personalfinance.features.users.dto.UserRequestDto;
import com.personalfinance.features.users.dto.UserResponseDto;
import com.personalfinance.features.users.entity.User;

public class UserMapper {

    private UserMapper() {
    }

    public static User toEntity(
            UserRequestDto dto,
            String email,
            String encodedPassword) {

        return User.builder()
                .name(dto.getName())
                .email(email)
                .password(encodedPassword)
                .build();
    }

    public static UserResponseDto toDto(User user) {

        return UserResponseDto.builder()
                .id(user.getId())
                .name(user.getName())
                .email(user.getEmail())
                .build();
    }
}