package com.personalfinance.features.household.service;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.household.dto.HouseholdDtos.AddMemberRequest;
import com.personalfinance.features.household.dto.HouseholdDtos.CreateHouseholdRequest;
import com.personalfinance.features.household.dto.HouseholdDtos.CurrencyBalanceTotal;
import com.personalfinance.features.household.dto.HouseholdDtos.HouseholdDetailResponse;
import com.personalfinance.features.household.dto.HouseholdDtos.HouseholdMemberResponse;
import com.personalfinance.features.household.dto.HouseholdDtos.HouseholdSummaryResponse;
import com.personalfinance.features.household.dto.HouseholdDtos.ShareAccountRequest;
import com.personalfinance.features.household.dto.HouseholdDtos.SharedAccountSummaryResponse;
import com.personalfinance.features.household.entity.HouseholdAccountShareEntity;
import com.personalfinance.features.household.entity.HouseholdEntity;
import com.personalfinance.features.household.entity.HouseholdMemberEntity;
import com.personalfinance.features.household.repository.HouseholdAccountShareRepository;
import com.personalfinance.features.household.repository.HouseholdMemberRepository;
import com.personalfinance.features.household.repository.HouseholdRepository;
import com.personalfinance.features.users.entity.UserEntity;
import com.personalfinance.features.users.repository.UserRepository;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.UUID;

@Service
public class HouseholdService {
    private static final String SYNC_STATUS =
            "API-backed membership and sharing available; cross-device offline sync is pending Module #31 expansion.";

    private final HouseholdRepository householdRepository;
    private final HouseholdMemberRepository memberRepository;
    private final HouseholdAccountShareRepository shareRepository;
    private final AccountRepository accountRepository;
    private final UserRepository userRepository;

    public HouseholdService(
            HouseholdRepository householdRepository,
            HouseholdMemberRepository memberRepository,
            HouseholdAccountShareRepository shareRepository,
            AccountRepository accountRepository,
            UserRepository userRepository) {
        this.householdRepository = householdRepository;
        this.memberRepository = memberRepository;
        this.shareRepository = shareRepository;
        this.accountRepository = accountRepository;
        this.userRepository = userRepository;
    }

    @Transactional
    public HouseholdDetailResponse createHousehold(String currentUserId, CreateHouseholdRequest request) {
        String name = request.name().trim();
        if (name.isEmpty()) {
            throw new IllegalArgumentException("Household name is required");
        }
        UserEntity owner = userRepository.findByIdAndDeletedAtIsNull(currentUserId)
                .orElseThrow(() -> new ResourceNotFoundException("User not found"));

        HouseholdEntity household = householdRepository.save(
                new HouseholdEntity(UUID.randomUUID().toString(), name, currentUserId));
        memberRepository.save(new HouseholdMemberEntity(
                UUID.randomUUID().toString(),
                household.getId(),
                currentUserId,
                "owner",
                "active",
                currentUserId,
                owner.getEmail()));

        return buildDetail(household, "owner");
    }

    @Transactional(readOnly = true)
    public List<HouseholdSummaryResponse> listMyHouseholds(String currentUserId) {
        List<HouseholdMemberEntity> memberships = memberRepository.findAllByUserIdAndStatus(currentUserId, "active");
        if (memberships.isEmpty()) {
            return List.of();
        }
        Map<String, String> roleByHousehold = new HashMap<>();
        List<String> householdIds = new ArrayList<>();
        for (HouseholdMemberEntity m : memberships) {
            householdIds.add(m.getHouseholdId());
            roleByHousehold.put(m.getHouseholdId(), m.getRole());
        }
        return householdRepository.findAllByIdInOrderByCreatedAtDesc(householdIds).stream()
                .map(h -> buildSummary(h, roleByHousehold.get(h.getId())))
                .toList();
    }

    @Transactional(readOnly = true)
    public HouseholdDetailResponse getHousehold(String currentUserId, String householdId) {
        HouseholdEntity household = householdRepository.findById(householdId)
                .orElseThrow(() -> new ResourceNotFoundException("Household not found"));
        HouseholdMemberEntity membership = requireActiveMember(currentUserId, householdId);
        return buildDetail(household, membership.getRole());
    }

    @Transactional
    public HouseholdMemberResponse addMember(String currentUserId, String householdId, AddMemberRequest request) {
        householdRepository.findById(householdId)
                .orElseThrow(() -> new ResourceNotFoundException("Household not found"));
        HouseholdMemberEntity actor = requireActiveMember(currentUserId, householdId);
        if (!"owner".equals(actor.getRole()) && !"admin".equals(actor.getRole())) {
            throw new AccessDeniedException("Only household owners or admins can add members");
        }

        UserEntity targetUser;
        if (request.userId() != null && !request.userId().isBlank()) {
            targetUser = userRepository.findByIdAndDeletedAtIsNull(request.userId().trim())
                    .orElseThrow(() -> new ResourceNotFoundException("Target user not found"));
        } else if (request.email() != null && !request.email().isBlank()) {
            targetUser = userRepository.findByEmailIgnoreCaseAndDeletedAtIsNull(request.email().trim())
                    .orElseThrow(() -> new ResourceNotFoundException("No active user found for the supplied email"));
        } else {
            throw new IllegalArgumentException("Either userId or email is required");
        }

        HouseholdMemberEntity member = memberRepository.findByHouseholdIdAndUserId(householdId, targetUser.getId())
                .map(existing -> {
                    if ("owner".equals(existing.getRole())) {
                        throw new ConflictException("Household owner membership cannot be modified");
                    }
                    existing.updateRole(request.role());
                    existing.updateStatus("active");
                    return existing;
                })
                .orElseGet(() -> new HouseholdMemberEntity(
                        UUID.randomUUID().toString(),
                        householdId,
                        targetUser.getId(),
                        request.role(),
                        "active",
                        currentUserId,
                        targetUser.getEmail()));
        HouseholdMemberEntity saved = memberRepository.save(member);
        return toMemberResponse(saved, targetUser);
    }

    @Transactional
    public void revokeMember(String currentUserId, String householdId, String memberId) {
        HouseholdMemberEntity actor = requireActiveMember(currentUserId, householdId);
        HouseholdMemberEntity target = memberRepository.findByIdAndHouseholdId(memberId, householdId)
                .orElseThrow(() -> new ResourceNotFoundException("Household member not found"));
        if ("owner".equals(target.getRole())) {
            throw new ConflictException("The household owner cannot be removed");
        }
        boolean isSelf = target.getUserId().equals(currentUserId);
        boolean isManager = "owner".equals(actor.getRole()) || "admin".equals(actor.getRole());
        if (!isSelf && !isManager) {
            throw new AccessDeniedException("Only owners, admins, or the member themselves can revoke membership");
        }
        target.updateStatus("revoked");
        memberRepository.save(target);

        // Automatically revoke accounts owned by the departing member from this household
        Instant now = Instant.now();
        for (HouseholdAccountShareEntity share : shareRepository.findAllByHouseholdIdAndRevokedAtIsNull(householdId)) {
            if (share.getOwnerUserId().equals(target.getUserId())) {
                share.revoke(now);
                shareRepository.save(share);
            }
        }
    }

    @Transactional
    public SharedAccountSummaryResponse shareAccount(
            String currentUserId,
            String householdId,
            ShareAccountRequest request) {
        requireActiveMember(currentUserId, householdId);
        AccountEntity account = accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull(request.accountId(), currentUserId)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found or not owned by the current user"));

        HouseholdAccountShareEntity share = shareRepository.findByHouseholdIdAndAccountId(householdId, account.getId())
                .map(existing -> {
                    if (!existing.getOwnerUserId().equals(currentUserId)) {
                        throw new AccessDeniedException("Only the account owner can modify sharing");
                    }
                    existing.reactivate(request.permission());
                    return existing;
                })
                .orElseGet(() -> new HouseholdAccountShareEntity(
                        UUID.randomUUID().toString(),
                        householdId,
                        account.getId(),
                        currentUserId,
                        request.permission()));
        HouseholdAccountShareEntity saved = shareRepository.save(share);
        return toShareResponse(saved, account);
    }

    @Transactional
    public void revokeShare(String currentUserId, String householdId, String shareId) {
        HouseholdMemberEntity actor = requireActiveMember(currentUserId, householdId);
        HouseholdAccountShareEntity share = shareRepository.findByIdAndHouseholdId(shareId, householdId)
                .orElseThrow(() -> new ResourceNotFoundException("Account share not found"));
        boolean isAccountOwner = share.getOwnerUserId().equals(currentUserId);
        boolean isHouseholdOwner = "owner".equals(actor.getRole());
        if (!isAccountOwner && !isHouseholdOwner) {
            throw new AccessDeniedException("Only the account owner or household owner can revoke sharing");
        }
        share.revoke(Instant.now());
        shareRepository.save(share);
    }

    private HouseholdMemberEntity requireActiveMember(String userId, String householdId) {
        return memberRepository.findByHouseholdIdAndUserId(householdId, userId)
                .filter(m -> "active".equals(m.getStatus()))
                .orElseThrow(() -> new AccessDeniedException("Active membership in this household is required"));
    }

    private HouseholdSummaryResponse buildSummary(HouseholdEntity household, String myRole) {
        int activeMembers = (int) memberRepository.findAllByHouseholdIdOrderByJoinedAtAsc(household.getId()).stream()
                .filter(m -> "active".equals(m.getStatus()))
                .count();
        List<SharedAccountSummaryResponse> sharedAccounts = loadSharedAccountSummaries(household.getId());
        Map<String, Long> totals = new TreeMap<>();
        for (SharedAccountSummaryResponse s : sharedAccounts) {
            totals.merge(s.currencyCode(), s.currentBalanceMinor(), Long::sum);
        }
        List<CurrencyBalanceTotal> currencyTotals = totals.entrySet().stream()
                .map(e -> new CurrencyBalanceTotal(e.getKey(), e.getValue()))
                .toList();
        return new HouseholdSummaryResponse(
                household.getId(),
                household.getName(),
                household.getCreatedByUserId(),
                myRole,
                activeMembers,
                sharedAccounts.size(),
                currencyTotals,
                household.getCreatedAt());
    }

    private HouseholdDetailResponse buildDetail(HouseholdEntity household, String myRole) {
        List<HouseholdMemberResponse> members = memberRepository.findAllByHouseholdIdOrderByJoinedAtAsc(household.getId())
                .stream()
                .map(m -> toMemberResponse(m, userRepository.findByIdAndDeletedAtIsNull(m.getUserId()).orElse(null)))
                .toList();
        List<SharedAccountSummaryResponse> sharedAccounts = loadSharedAccountSummaries(household.getId());
        Map<String, Long> totals = new TreeMap<>();
        for (SharedAccountSummaryResponse s : sharedAccounts) {
            totals.merge(s.currencyCode(), s.currentBalanceMinor(), Long::sum);
        }
        int activeMembers = (int) members.stream().filter(m -> "active".equals(m.status())).count();
        List<CurrencyBalanceTotal> currencyTotals = totals.entrySet().stream()
                .map(e -> new CurrencyBalanceTotal(e.getKey(), e.getValue()))
                .toList();
        HouseholdSummaryResponse summary = new HouseholdSummaryResponse(
                household.getId(),
                household.getName(),
                household.getCreatedByUserId(),
                myRole,
                activeMembers,
                sharedAccounts.size(),
                currencyTotals,
                household.getCreatedAt());
        return new HouseholdDetailResponse(summary, members, sharedAccounts, SYNC_STATUS);
    }

    private List<SharedAccountSummaryResponse> loadSharedAccountSummaries(String householdId) {
        List<SharedAccountSummaryResponse> result = new ArrayList<>();
        for (HouseholdAccountShareEntity share : shareRepository.findAllByHouseholdIdAndRevokedAtIsNull(householdId)) {
            accountRepository.findByIdAndOwnerIdAndDeletedAtIsNull(share.getAccountId(), share.getOwnerUserId())
                    .ifPresent(account -> result.add(toShareResponse(share, account)));
        }
        return result;
    }

    private static HouseholdMemberResponse toMemberResponse(HouseholdMemberEntity m, UserEntity user) {
        return new HouseholdMemberResponse(
                m.getId(),
                m.getHouseholdId(),
                m.getUserId(),
                user != null ? user.getEmail() : m.getInvitedEmail(),
                user != null ? user.getFullName() : null,
                m.getRole(),
                m.getStatus(),
                m.getJoinedAt());
    }

    private static SharedAccountSummaryResponse toShareResponse(
            HouseholdAccountShareEntity share, AccountEntity account) {
        return new SharedAccountSummaryResponse(
                share.getId(),
                share.getHouseholdId(),
                account.getId(),
                share.getOwnerUserId(),
                account.getName(),
                account.getType(),
                account.getCurrencyCode().trim().toUpperCase(),
                account.getCurrentBalanceMinor(),
                share.getPermission(),
                share.getSharedAt());
    }
}
