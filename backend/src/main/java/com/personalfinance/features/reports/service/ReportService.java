package com.personalfinance.features.reports.service;

import com.personalfinance.features.reports.dto.ReportResponse;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.repository.TransactionRepository;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.http.HttpStatus;

import java.time.LocalDate;
import java.util.List;
import java.util.Locale;

@Service
@Transactional(readOnly = true)
public class ReportService {

    private final TransactionRepository transactionRepository;

    public ReportService(
            TransactionRepository transactionRepository) {

        this.transactionRepository = transactionRepository;
    }

    public ReportResponse generateReport(
            String ownerId,
            LocalDate startDate,
            LocalDate endDate,
            String currencyCode) {

        if (startDate == null || endDate == null) {

            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Start date and end date are required"
            );
        }

        if (startDate.isAfter(endDate)) {

            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Start date cannot be after end date"
            );
        }

        if (currencyCode == null ||
                !currencyCode.matches("[a-zA-Z]{3}")) {

            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Invalid currency code"
            );
        }

        String currency =
                currencyCode.toUpperCase(Locale.ROOT);

        List<TransactionEntity> transactions =
                transactionRepository
                    .findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc(
                            ownerId
                    );

        List<TransactionEntity> filteredTransactions =
                transactions.stream()

                    .filter(transaction ->
                            transaction.getStatus()
                                    == TransactionStatus.COMPLETED)

                    .filter(transaction ->
                            !transaction.getLocalDate()
                                    .isBefore(startDate))

                    .filter(transaction ->
                            !transaction.getLocalDate()
                                    .isAfter(endDate))

                    .filter(transaction ->
                            currency.equalsIgnoreCase(
                                    transaction.getCurrencyCode()
                            ))

                    .filter(transaction ->
                            transaction.getType()
                                    == TransactionType.INCOME
                            ||
                            transaction.getType()
                                    == TransactionType.EXPENSE)

                    .toList();

        long totalIncome = filteredTransactions.stream()

                .filter(transaction ->
                        transaction.getType()
                                == TransactionType.INCOME)

                .mapToLong(TransactionEntity::getAmountMinor)

                .sum();

        long totalExpense = filteredTransactions.stream()

                .filter(transaction ->
                        transaction.getType()
                                == TransactionType.EXPENSE)

                .mapToLong(TransactionEntity::getAmountMinor)

                .sum();

        long netIncome = totalIncome - totalExpense;

        return new ReportResponse(

                startDate,

                endDate,

                currency,

                totalIncome,

                totalExpense,

                netIncome,

                filteredTransactions.size()
        );
    }
}