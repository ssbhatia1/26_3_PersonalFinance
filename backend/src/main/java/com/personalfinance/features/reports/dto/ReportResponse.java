package com.personalfinance.features.reports.dto;

import java.time.LocalDate;

public record ReportResponse(

        LocalDate startDate,

        LocalDate endDate,

        String currencyCode,

        long totalIncomeMinor,

        long totalExpenseMinor,

        long netIncomeMinor,

        long transactionCount

) {
}