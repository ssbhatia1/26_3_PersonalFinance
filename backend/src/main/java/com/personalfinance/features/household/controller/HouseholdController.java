package com.personalfinance.features.household.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.household.dto.HouseholdDtos.AddMemberRequest;
import com.personalfinance.features.household.dto.HouseholdDtos.CreateHouseholdRequest;
import com.personalfinance.features.household.dto.HouseholdDtos.HouseholdDetailResponse;
import com.personalfinance.features.household.dto.HouseholdDtos.HouseholdMemberResponse;
import com.personalfinance.features.household.dto.HouseholdDtos.HouseholdSummaryResponse;
import com.personalfinance.features.household.dto.HouseholdDtos.ShareAccountRequest;
import com.personalfinance.features.household.dto.HouseholdDtos.SharedAccountSummaryResponse;
import com.personalfinance.features.household.service.HouseholdService;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/v1/households")
public class HouseholdController {
    private final HouseholdService service;
    private final CurrentUserContext currentUserContext;

    public HouseholdController(HouseholdService service, CurrentUserContext currentUserContext) {
        this.service = service;
        this.currentUserContext = currentUserContext;
    }

    @PostMapping
    public ApiResponse<HouseholdDetailResponse> create(@Valid @RequestBody CreateHouseholdRequest request) {
        return ApiResponse.ok("Household created", service.createHousehold(currentUserContext.requireCurrentPrincipalName(), request));
    }

    @GetMapping
    public ApiResponse<List<HouseholdSummaryResponse>> list() {
        return ApiResponse.ok("Households retrieved", service.listMyHouseholds(currentUserContext.requireCurrentPrincipalName()));
    }

    @GetMapping("/{householdId}")
    public ApiResponse<HouseholdDetailResponse> get(@PathVariable String householdId) {
        return ApiResponse.ok("Household retrieved", service.getHousehold(currentUserContext.requireCurrentPrincipalName(), householdId));
    }

    @PostMapping("/{householdId}/members")
    public ApiResponse<HouseholdMemberResponse> addMember(
            @PathVariable String householdId,
            @Valid @RequestBody AddMemberRequest request) {
        return ApiResponse.ok("Household member added", service.addMember(currentUserContext.requireCurrentPrincipalName(), householdId, request));
    }

    @DeleteMapping("/{householdId}/members/{memberId}")
    public ApiResponse<Void> revokeMember(
            @PathVariable String householdId,
            @PathVariable String memberId) {
        service.revokeMember(currentUserContext.requireCurrentPrincipalName(), householdId, memberId);
        return ApiResponse.ok("Household member revoked", null);
    }

    @PostMapping("/{householdId}/shares")
    public ApiResponse<SharedAccountSummaryResponse> shareAccount(
            @PathVariable String householdId,
            @Valid @RequestBody ShareAccountRequest request) {
        return ApiResponse.ok("Account shared", service.shareAccount(currentUserContext.requireCurrentPrincipalName(), householdId, request));
    }

    @DeleteMapping("/{householdId}/shares/{shareId}")
    public ApiResponse<Void> revokeShare(
            @PathVariable String householdId,
            @PathVariable String shareId) {
        service.revokeShare(currentUserContext.requireCurrentPrincipalName(), householdId, shareId);
        return ApiResponse.ok("Account share revoked", null);
    }
}
