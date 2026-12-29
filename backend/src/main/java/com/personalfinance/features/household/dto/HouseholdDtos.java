package com.personalfinance.features.household.dto;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

import java.time.Instant;
import java.util.List;

public final class HouseholdDtos {
    private HouseholdDtos() { }

    public record CreateHouseholdRequest(@NotBlank @Size(max = 120) String name) { }

    public record AddMemberRequest(
            @Size(max = 128) String userId,
            @Email @Size(max = 320) String email,
            @NotBlank
            @Pattern(regexp = "admin|contributor|viewer", message = "Role must be admin, contributor, or viewer")
            String role
    ) { }

    public record ShareAccountRequest(
            @NotBlank @Size(max = 128) String accountId,
            @NotBlank
            @Pattern(regexp = "view|transact|manage", message = "Permission must be view, transact, or manage")
            String permission
    ) { }

    public record HouseholdMemberResponse(
            String id,
            String householdId,
            String userId,
            String email,
            String fullName,
            String role,
            String status,
            Instant joinedAt
    ) { }

    public record SharedAccountSummaryResponse(
            String shareId,
            String householdId,
            String accountId,
            String ownerUserId,
            String accountName,
            String accountType,
            String currencyCode,
            long currentBalanceMinor,
            String permission,
            Instant sharedAt
    ) { }

    public record HouseholdSummaryResponse(
            String id,
            String name,
            String createdByUserId,
            String myRole,
            int activeMemberCount,
            int sharedAccountCount,
            List<CurrencyBalanceTotal> totalsByCurrency,
            Instant createdAt
    ) { }

    public record CurrencyBalanceTotal(String currencyCode, long totalBalanceMinor) { }

    public record HouseholdDetailResponse(
            HouseholdSummaryResponse summary,
            List<HouseholdMemberResponse> members,
            List<SharedAccountSummaryResponse> sharedAccounts,
            String syncStatus
    ) { }
}
