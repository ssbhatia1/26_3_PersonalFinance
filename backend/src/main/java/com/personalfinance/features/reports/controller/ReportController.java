package com.personalfinance.features.reports.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;

import com.personalfinance.features.reports.dto.ReportResponse;
import com.personalfinance.features.reports.service.ReportService;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;
import java.time.YearMonth;
import java.time.DateTimeException;

import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/reports")
@SecurityRequirement(name = "bearerAuth")
public class ReportController {

    private final ReportService reportService;

    private final CurrentUserContext currentUserContext;

    public ReportController(
            ReportService reportService,
            CurrentUserContext currentUserContext) {

        this.reportService = reportService;

        this.currentUserContext = currentUserContext;
    }

    // Date-wise Financial Report

    @GetMapping("/summary")
    @Operation(summary = "Generate date-wise financial report")
    public ApiResponse<ReportResponse> getSummary(

            @RequestParam
            @DateTimeFormat(
                    iso = DateTimeFormat.ISO.DATE)
            LocalDate startDate,

            @RequestParam
            @DateTimeFormat(
                    iso = DateTimeFormat.ISO.DATE)
            LocalDate endDate,

            @RequestParam(defaultValue = "INR")
            String currencyCode) {

        String ownerId =
                currentUserContext
                        .requireCurrentPrincipalName();

        ReportResponse response =
                reportService.generateReport(

                        ownerId,

                        startDate,

                        endDate,

                        currencyCode
                );

        return ApiResponse.ok(
                "Financial report generated successfully",
                response
        );
    }

    // Monthly Financial Report

    @GetMapping("/monthly")
    @Operation(summary = "Generate monthly financial report")
    public ApiResponse<ReportResponse> getMonthlyReport(

            @RequestParam int year,

            @RequestParam int month,

            @RequestParam(defaultValue = "INR")
            String currencyCode) {

        YearMonth yearMonth;

        try {

            yearMonth = YearMonth.of(year, month);

        } catch (DateTimeException exception) {

            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Invalid year or month"
            );
        }

        LocalDate startDate =
                yearMonth.atDay(1);

        LocalDate endDate =
                yearMonth.atEndOfMonth();

        String ownerId =
                currentUserContext
                        .requireCurrentPrincipalName();

        ReportResponse response =
                reportService.generateReport(

                        ownerId,

                        startDate,

                        endDate,

                        currencyCode
                );

        return ApiResponse.ok(
                "Monthly report generated successfully",
                response
        );
    }
}