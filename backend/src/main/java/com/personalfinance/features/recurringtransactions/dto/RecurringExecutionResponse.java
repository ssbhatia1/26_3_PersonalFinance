package com.personalfinance.features.recurringtransactions.dto;

public record RecurringExecutionResponse(RecurringTransactionResponse schedule, int generatedCount,
                                         boolean moreDue, boolean amountRequired) { }
