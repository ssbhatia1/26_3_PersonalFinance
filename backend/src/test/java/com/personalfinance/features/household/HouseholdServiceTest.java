package com.personalfinance.features.household;

import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.household.dto.HouseholdDtos.CreateHouseholdRequest;
import com.personalfinance.features.household.entity.HouseholdEntity;
import com.personalfinance.features.household.entity.HouseholdMemberEntity;
import com.personalfinance.features.household.repository.HouseholdAccountShareRepository;
import com.personalfinance.features.household.repository.HouseholdMemberRepository;
import com.personalfinance.features.household.repository.HouseholdRepository;
import com.personalfinance.features.household.service.HouseholdService;
import com.personalfinance.features.users.entity.UserEntity;
import com.personalfinance.features.users.repository.UserRepository;
import org.junit.jupiter.api.Test;
import org.springframework.security.access.AccessDeniedException;

import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class HouseholdServiceTest {
    private final HouseholdRepository householdRepository = mock(HouseholdRepository.class);
    private final HouseholdMemberRepository memberRepository = mock(HouseholdMemberRepository.class);
    private final HouseholdAccountShareRepository shareRepository = mock(HouseholdAccountShareRepository.class);
    private final AccountRepository accountRepository = mock(AccountRepository.class);
    private final UserRepository userRepository = mock(UserRepository.class);
    private final HouseholdService service = new HouseholdService(
            householdRepository, memberRepository, shareRepository, accountRepository, userRepository);

    @Test
    void rejectsNonMemberAccess() {
        HouseholdEntity household = new HouseholdEntity("h1", "Family", "u1");
        when(householdRepository.findById("h1")).thenReturn(Optional.of(household));
        when(memberRepository.findByHouseholdIdAndUserId("h1", "u_outsider")).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.getHousehold("u_outsider", "h1"))
                .isInstanceOf(AccessDeniedException.class);
    }

    @Test
    void createsHouseholdWithOwnerMembership() {
        UserEntity owner = mock(UserEntity.class);
        when(owner.getEmail()).thenReturn("u1@example.com");
        when(owner.getFullName()).thenReturn("Owner One");
        when(userRepository.findByIdAndDeletedAtIsNull("u1")).thenReturn(Optional.of(owner));

        HouseholdEntity savedHousehold = new HouseholdEntity("h1", "Home", "u1");
        when(householdRepository.save(any(HouseholdEntity.class))).thenReturn(savedHousehold);
        when(householdRepository.findById("h1")).thenReturn(Optional.of(savedHousehold));

        HouseholdMemberEntity ownerMember = new HouseholdMemberEntity(
                "m1", "h1", "u1", "owner", "active", "u1", "u1@example.com");
        when(memberRepository.save(any(HouseholdMemberEntity.class))).thenReturn(ownerMember);
        when(memberRepository.findAllByHouseholdIdOrderByJoinedAtAsc("h1")).thenReturn(List.of(ownerMember));
        when(shareRepository.findAllByHouseholdIdAndRevokedAtIsNull("h1")).thenReturn(List.of());

        var detail = service.createHousehold("u1", new CreateHouseholdRequest("Home"));
        assertThat(detail.summary().name()).isEqualTo("Home");
        assertThat(detail.summary().myRole()).isEqualTo("owner");
        assertThat(detail.summary().activeMemberCount()).isEqualTo(1);
    }
}
