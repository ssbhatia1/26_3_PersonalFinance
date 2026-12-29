package com.personalfinance.features.debtplanner;

import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.debtplanner.controller.DebtPlannerController;
import com.personalfinance.features.debtplanner.dto.DebtPlannerDtos.SimulateDebtPayoffRequest;
import com.personalfinance.features.debtplanner.service.DebtPlannerService;
import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.Map;

import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class DebtPlannerControllerTest {
    private final DebtPlannerService service = mock(DebtPlannerService.class);
    private final CurrentUserContext currentUserContext = mock(CurrentUserContext.class);
    private final DebtPlannerController controller =
            new DebtPlannerController(service, currentUserContext);

    @Test
    void overviewUsesOnlyAuthenticatedOwnerForLoanSelection() {
        when(currentUserContext.requireCurrentPrincipalName()).thenReturn("owner-1");
        when(service.buildPlans("owner-1", 0)).thenReturn(List.of());

        controller.overview(0);

        verify(service).buildPlans("owner-1", 0);
    }

    @Test
    void simulationRequestCannotSupplyLoanIdsOrAnotherOwner() {
        when(currentUserContext.requireCurrentPrincipalName()).thenReturn("owner-1");
        when(service.buildPlans("owner-1", 2500)).thenReturn(List.of());

        controller.simulate(new SimulateDebtPayoffRequest(2500));

        verify(service).buildPlans("owner-1", 2500);
    }

    @Test
    void simulationAcceptsCurrencySpecificExtraPaymentsForAuthenticatedOwner() {
        when(currentUserContext.requireCurrentPrincipalName()).thenReturn("owner-1");
        Map<String, Long> extras = Map.of("INR", 10_000L, "JPY", 100L);
        when(service.buildPlans("owner-1", extras)).thenReturn(List.of());

        controller.simulate(new SimulateDebtPayoffRequest(null, extras));

        verify(service).buildPlans("owner-1", extras);
    }
}
