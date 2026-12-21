package com.personalfinance.features.synchronization.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.Size;
import java.util.List;

public record SyncPushRequest(@NotEmpty @Size(max = 100) List<@Valid SyncOperation> operations) { }
