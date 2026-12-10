package com.personalfinance.features.users.service;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.users.dto.UserRequestDto;
import com.personalfinance.features.users.dto.UserResponseDto;
import com.personalfinance.features.users.entity.User;
import com.personalfinance.features.users.mapper.UserMapper;
import com.personalfinance.features.users.repository.UserRepository;

import lombok.RequiredArgsConstructor;

import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Locale;

@Service
@RequiredArgsConstructor
@Transactional
public class UserServiceImpl implements UserService {

    private final UserRepository repository;

    private final PasswordEncoder passwordEncoder;


    // CREATE USER

    @Override
    public UserResponseDto create(UserRequestDto request) {

        String email = normalizeEmail(request.getEmail());

        if (repository.existsByEmail(email)) {

            throw new IllegalArgumentException(
                    "Email already exists");
        }

        String encodedPassword =
                encodePassword(request.getPassword());

        User user = UserMapper.toEntity(
                request,
                email,
                encodedPassword);

        User savedUser = repository.save(user);

        return UserMapper.toDto(savedUser);
    }


    // GET USER BY ID

    @Override
    @Transactional(readOnly = true)
    public UserResponseDto getById(Long id) {

        User user = repository.findById(id)
                .orElseThrow(() ->
                        new ResourceNotFoundException(
                                "User not found: " + id));

        return UserMapper.toDto(user);
    }


    // GET ALL USERS

    @Override
    @Transactional(readOnly = true)
    public List<UserResponseDto> getAll() {

        return repository.findAll()
                .stream()
                .map(UserMapper::toDto)
                .toList();
    }


    // UPDATE USER

    @Override
    public UserResponseDto update(
            Long id,
            UserRequestDto request) {

        User user = repository.findById(id)
                .orElseThrow(() ->
                        new ResourceNotFoundException(
                                "User not found: " + id));

        String email = normalizeEmail(request.getEmail());

        if (!user.getEmail().equals(email)
                && repository.existsByEmail(email)) {

            throw new IllegalArgumentException(
                    "Email already exists");
        }

        user.setName(request.getName());

        user.setEmail(email);

        user.setPassword(
                encodePassword(request.getPassword()));

        User updatedUser = repository.save(user);

        return UserMapper.toDto(updatedUser);
    }


    // DELETE USER

    @Override
    public void delete(Long id) {

        User user = repository.findById(id)
                .orElseThrow(() ->
                        new ResourceNotFoundException(
                                "User not found: " + id));

        repository.delete(user);
    }


    // NORMALIZE EMAIL

    private String normalizeEmail(String email) {

        return email.trim().toLowerCase(Locale.ROOT);
    }


    // HASH PASSWORD

    private String encodePassword(String password) {

        if (password.getBytes(StandardCharsets.UTF_8).length > 72) {

            throw new IllegalArgumentException(
                    "Password must not exceed 72 bytes");
        }

        return passwordEncoder.encode(password);
    }
}