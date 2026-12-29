package com.personalfinance.features.taxplanning.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.taxplanning.dto.TaxPlanningDtos.TaxSummaryResponse;
import com.personalfinance.features.taxplanning.dto.TaxPlanningDtos.TaxTagResponse;
import com.personalfinance.features.taxplanning.dto.TaxPlanningDtos.UpsertTaxTagRequest;
import com.personalfinance.features.taxplanning.service.TaxPlanningService;
import jakarta.validation.Valid;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.LocalDate;
import java.util.List;

@RestController
@RequestMapping("/api/v1/tax-planning")
public class TaxPlanningController {
    private final TaxPlanningService service;
    private final CurrentUserContext currentUserContext;

    public TaxPlanningController(TaxPlanningService service, CurrentUserContext currentUserContext) {
        this.service = service;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping("/tags")
    public ApiResponse<List<TaxTagResponse>> listTags() {
        return ApiResponse.ok("Tax category tags retrieved", service.listTags(currentUserContext.requireCurrentPrincipalName()));
    }

    @PutMapping("/tags")
    public ApiResponse<TaxTagResponse> upsertTag(@Valid @RequestBody UpsertTaxTagRequest request) {
        return ApiResponse.ok("Tax category tag saved", service.upsertTag(currentUserContext.requireCurrentPrincipalName(), request));
    }

    @DeleteMapping("/tags/{id}")
    public ApiResponse<Void> deleteTag(@PathVariable String id) {
        service.deleteTag(currentUserContext.requireCurrentPrincipalName(), id);
        return ApiResponse.ok("Tax category tag deleted", null);
    }

    @GetMapping("/summary")
    public ApiResponse<TaxSummaryResponse> summary(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate startDate,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate endDate,
            @RequestParam(required = false) Double effectiveRatePercent) {
        return ApiResponse.ok("Tax summary generated", service.buildSummary(
                currentUserContext.requireCurrentPrincipalName(), startDate, endDate, effectiveRatePercent));
    }

    @GetMapping("/export")
    public ResponseEntity<String> exportCsv(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate startDate,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate endDate,
            @RequestParam(required = false) Double effectiveRatePercent) {
        String csv = service.exportCsv(
                currentUserContext.requireCurrentPrincipalName(), startDate, endDate, effectiveRatePercent);
        return ResponseEntity.ok()
                .contentType(MediaType.parseMediaType("text/csv; charset=UTF-8"))
                .header(HttpHeaders.CONTENT_DISPOSITION,
                        "attachment; filename=\"tax-summary-" + startDate + "-to-" + endDate + ".csv\"")
                .body(csv);
    }
}
