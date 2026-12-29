package com.personalfinance.features.receiptocr.service;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.features.receiptocr.dto.ReceiptOcrDtos.LineItemDto;
import org.springframework.stereotype.Component;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.Currency;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Deterministic parser and normalizer for OCR-extracted receipt text.
 * Never fabricates missing values; records explicit warnings on ambiguity or arithmetic mismatch.
 */
@Component
public class ReceiptFieldNormalizer {
    private static final Pattern CURRENCY_CODE_PATTERN =
            Pattern.compile("\\b(INR|USD|EUR|GBP|JPY|AUD|CAD|SGD|AED|BHD|KWD)\\b", Pattern.CASE_INSENSITIVE);
    private static final Pattern ISO_DATE_PATTERN =
            Pattern.compile("\\b(\\d{4})[-/](\\d{1,2})[-/](\\d{1,2})(?:[T\\s](\\d{1,2}:\\d{2}(?::\\d{2})?))?\\b");
    private static final Pattern SLASH_DATE_PATTERN =
            Pattern.compile("\\b(\\d{1,2})[/-](\\d{1,2})[/-](\\d{2,4})(?:[\\s,]+(\\d{1,2}:\\d{2}(?::\\d{2})?))?\\b");
    private static final Pattern AMOUNT_TOKEN =
            Pattern.compile("([₹$€£¥]|\\b(?:INR|USD|EUR|GBP|JPY|RS\\.?))?\\s*(-?(?:\\d{1,3}(?:[,.]\\d{3})+|\\d+)(?:[.,]\\d{1,3})?)",
                    Pattern.CASE_INSENSITIVE);
    private static final Pattern LINE_ITEM_PATTERN =
            Pattern.compile("^(.{2,60}?)\\s+(\\d+(?:\\.\\d+)?)\\s*[xX*]\\s*([₹$€£¥]?\\d+(?:[.,]\\d{1,2})?)\\s+([₹$€£¥]?\\d+(?:[.,]\\d{1,2})?)$");
    private static final Pattern SIMPLE_ITEM_PATTERN =
            Pattern.compile("^([A-Za-z][A-Za-z0-9\\s&'\\-./]{1,48}?)\\s{2,}([₹$€£¥]?\\d{1,6}(?:[.,]\\d{1,2})?)$");

    private final ObjectMapper objectMapper;

    public ReceiptFieldNormalizer(ObjectMapper objectMapper) {
        this.objectMapper = objectMapper;
    }

    public NormalizedReceiptResult normalize(String rawText) {
        List<String> warnings = new ArrayList<>();
        Map<String, Double> confidence = new LinkedHashMap<>();

        if (rawText == null || rawText.isBlank()) {
            warnings.add("OCR returned no readable text.");
            return new NormalizedReceiptResult(
                    null, null, null, null, null, null, null, null,
                    "[]", toJson(confidence), toJson(warnings));
        }

        List<String> lines = rawText.lines()
                .map(String::trim)
                .filter(l -> !l.isEmpty())
                .toList();

        String merchantName = extractMerchant(lines, confidence, warnings);
        String currencyCode = detectCurrency(rawText, confidence, warnings);
        int decimals = fractionDigits(currencyCode);

        String receiptDateTime = extractDateTime(rawText, confidence, warnings);
        String paymentMethod = extractPaymentMethod(rawText, confidence);

        List<Long> totalCandidates = new ArrayList<>();
        Long subtotalMinor = null;
        Long taxMinor = null;
        Long discountMinor = null;
        List<LineItemDto> lineItems = new ArrayList<>();

        for (String line : lines) {
            String lower = line.toLowerCase(Locale.ROOT);
            if (lower.contains("subtotal") || lower.contains("sub total") || lower.contains("sub-total")) {
                Long val = extractLastAmountMinor(line, decimals);
                if (val != null && val >= 0) {
                    subtotalMinor = val;
                    confidence.put("subtotalAmount", 0.85);
                }
                continue;
            }
            if (lower.matches(".*\\b(tax|gst|vat|cgst|sgst|igst)\\b.*")) {
                Long val = extractLastAmountMinor(line, decimals);
                if (val != null && val >= 0) {
                    taxMinor = (taxMinor == null ? 0L : taxMinor) + val;
                    confidence.put("taxAmount", 0.82);
                }
                continue;
            }
            if (lower.contains("discount") || lower.contains("savings") || lower.contains("promo")) {
                Long val = extractLastAmountMinor(line, decimals);
                if (val != null) {
                    discountMinor = Math.abs(val);
                    confidence.put("discountAmount", 0.80);
                }
                continue;
            }
            if ((lower.contains("grand total") || lower.contains("amount due") || lower.contains("net payable")
                    || lower.matches(".*\\btotal\\b.*"))
                    && !lower.contains("subtotal")) {
                Long val = extractLastAmountMinor(line, decimals);
                if (val != null && val > 0) {
                    totalCandidates.add(val);
                }
                continue;
            }

            LineItemDto item = parseLineItem(line, decimals);
            if (item != null) {
                lineItems.add(item);
            }
        }

        Long totalMinor = null;
        if (!totalCandidates.isEmpty()) {
            totalMinor = totalCandidates.get(totalCandidates.size() - 1);
            Set<Long> distinct = new LinkedHashSet<>(totalCandidates);
            if (distinct.size() > 1) {
                confidence.put("totalAmount", 0.62);
                warnings.add("Multiple candidate totals detected; selected final total for review.");
            } else {
                confidence.put("totalAmount", 0.90);
            }
        } else {
            warnings.add("Total amount was not clearly identified; manual entry required.");
        }

        if (subtotalMinor != null && totalMinor != null) {
            long expected = subtotalMinor + (taxMinor == null ? 0L : taxMinor) - (discountMinor == null ? 0L : discountMinor);
            if (Math.abs(expected - totalMinor) > 1L) {
                warnings.add("Arithmetic mismatch: subtotal + tax - discount (" + expected
                        + " minor) does not equal extracted total (" + totalMinor + " minor).");
            }
        }

        if (!lineItems.isEmpty() && subtotalMinor != null) {
            long lineSum = lineItems.stream()
                    .mapToLong(i -> i.lineTotalMinor() == null ? 0L : i.lineTotalMinor())
                    .sum();
            if (lineSum > 0 && Math.abs(lineSum - subtotalMinor) > 2L) {
                warnings.add("Line items sum (" + lineSum + " minor) differs from extracted subtotal ("
                        + subtotalMinor + " minor).");
            }
        }

        if (currencyCode == null) {
            warnings.add("Currency could not be identified with certainty; confirm target currency before posting.");
        }

        return new NormalizedReceiptResult(
                merchantName,
                receiptDateTime,
                currencyCode,
                totalMinor,
                subtotalMinor,
                taxMinor,
                discountMinor,
                paymentMethod,
                toJson(lineItems),
                toJson(confidence),
                toJson(warnings)
        );
    }

    private String extractMerchant(List<String> lines, Map<String, Double> confidence, List<String> warnings) {
        for (String line : lines) {
            String lower = line.toLowerCase(Locale.ROOT);
            if (lower.startsWith("receipt") || lower.startsWith("invoice") || lower.startsWith("tax invoice")
                    || lower.startsWith("date") || lower.matches("^[0-9\\W]+$")) {
                continue;
            }
            if (line.length() >= 2 && line.length() <= 100) {
                confidence.put("merchantName", 0.78);
                return line;
            }
        }
        warnings.add("Merchant name could not be determined.");
        return null;
    }

    private String detectCurrency(String text, Map<String, Double> confidence, List<String> warnings) {
        Set<String> found = new LinkedHashSet<>();
        Matcher isoMatcher = CURRENCY_CODE_PATTERN.matcher(text);
        while (isoMatcher.find()) {
            found.add(isoMatcher.group(1).toUpperCase(Locale.ROOT));
        }
        if (text.contains("₹") || text.toUpperCase(Locale.ROOT).contains("RS.")) found.add("INR");
        if (text.contains("€")) found.add("EUR");
        if (text.contains("£")) found.add("GBP");
        if (text.contains("¥")) found.add("JPY");
        if (text.contains("$")) found.add("USD");

        if (found.size() == 1) {
            confidence.put("currencyCode", 0.90);
            return found.iterator().next();
        }
        if (found.size() > 1) {
            confidence.put("currencyCode", 0.45);
            warnings.add("Multiple currency symbols or codes found: " + String.join(", ", found) + ".");
            return null;
        }
        return null;
    }

    private String extractDateTime(String text, Map<String, Double> confidence, List<String> warnings) {
        Matcher iso = ISO_DATE_PATTERN.matcher(text);
        if (iso.find()) {
            try {
                int year = Integer.parseInt(iso.group(1));
                int month = Integer.parseInt(iso.group(2));
                int day = Integer.parseInt(iso.group(3));
                LocalDate date = LocalDate.of(year, month, day);
                confidence.put("receiptDateTime", 0.92);
                String time = iso.group(4);
                return time == null ? date.toString() : date + " " + time;
            } catch (RuntimeException ignored) { }
        }

        Matcher slash = SLASH_DATE_PATTERN.matcher(text);
        if (slash.find()) {
            int first = Integer.parseInt(slash.group(1));
            int second = Integer.parseInt(slash.group(2));
            int yearRaw = Integer.parseInt(slash.group(3));
            int year = yearRaw < 100 ? 2000 + yearRaw : yearRaw;
            String time = slash.group(4);

            if (first <= 12 && second <= 12 && first != second) {
                warnings.add("Receipt date '" + slash.group(0) + "' is ambiguous between DD/MM and MM/DD; verify date before confirming.");
                confidence.put("receiptDateTime", 0.40);
                try {
                    LocalDate dmy = LocalDate.of(year, second, first);
                    return time == null ? dmy.toString() : dmy + " " + time;
                } catch (RuntimeException ignored) { }
            }
            if (first > 12 && second <= 12) {
                try {
                    LocalDate dmy = LocalDate.of(year, second, first);
                    confidence.put("receiptDateTime", 0.85);
                    return time == null ? dmy.toString() : dmy + " " + time;
                } catch (RuntimeException ignored) { }
            }
            if (second > 12 && first <= 12) {
                try {
                    LocalDate mdy = LocalDate.of(year, first, second);
                    confidence.put("receiptDateTime", 0.85);
                    return time == null ? mdy.toString() : mdy + " " + time;
                } catch (RuntimeException ignored) { }
            }
            if (first == second && first <= 12) {
                try {
                    LocalDate d = LocalDate.of(year, first, second);
                    confidence.put("receiptDateTime", 0.88);
                    return time == null ? d.toString() : d + " " + time;
                } catch (RuntimeException ignored) { }
            }
        }
        return null;
    }

    private String extractPaymentMethod(String text, Map<String, Double> confidence) {
        String upper = text.toUpperCase(Locale.ROOT);
        for (String method : List.of("UPI", "VISA", "MASTERCARD", "AMEX", "DEBIT CARD", "CREDIT CARD", "CARD", "CASH", "NET BANKING")) {
            if (upper.contains(method)) {
                confidence.put("paymentMethod", 0.75);
                return method;
            }
        }
        return null;
    }

    private LineItemDto parseLineItem(String line, int decimals) {
        Matcher qtyMatcher = LINE_ITEM_PATTERN.matcher(line);
        if (qtyMatcher.find()) {
            String desc = qtyMatcher.group(1).trim();
            double qty = Double.parseDouble(qtyMatcher.group(2));
            Long unit = parseAmountToMinor(qtyMatcher.group(3), decimals);
            Long total = parseAmountToMinor(qtyMatcher.group(4), decimals);
            return new LineItemDto(desc, qty, unit, total);
        }
        Matcher simpleMatcher = SIMPLE_ITEM_PATTERN.matcher(line);
        if (simpleMatcher.find()) {
            String desc = simpleMatcher.group(1).trim();
            Long total = parseAmountToMinor(simpleMatcher.group(2), decimals);
            if (total != null && total > 0) {
                return new LineItemDto(desc, 1.0, total, total);
            }
        }
        return null;
    }

    public static Long extractLastAmountMinor(String line, int decimals) {
        Matcher m = AMOUNT_TOKEN.matcher(line);
        String last = null;
        while (m.find()) {
            last = m.group(2);
        }
        return last == null ? null : parseAmountToMinor(last, decimals);
    }

    public static Long parseAmountToMinor(String rawAmount, int decimals) {
        if (rawAmount == null || rawAmount.isBlank()) return null;
        String cleaned = rawAmount.replaceAll("[^0-9.,\\-]", "").trim();
        if (cleaned.isEmpty() || "-".equals(cleaned)) return null;

        // Normalize comma vs dot decimal separator deterministically
        int lastComma = cleaned.lastIndexOf(',');
        int lastDot = cleaned.lastIndexOf('.');
        String normalized;
        if (lastComma > -1 && lastDot > -1) {
            if (lastComma > lastDot) {
                // European e.g. 1.234,56
                normalized = cleaned.replace(".", "").replace(',', '.');
            } else {
                // US/IN e.g. 1,234.56
                normalized = cleaned.replace(",", "");
            }
        } else if (lastComma > -1) {
            int digitsAfter = cleaned.length() - lastComma - 1;
            if (digitsAfter == 2 || digitsAfter == 1 || (digitsAfter == 3 && decimals == 3)) {
                normalized = cleaned.replace(',', '.');
            } else {
                normalized = cleaned.replace(",", "");
            }
        } else {
            normalized = cleaned;
        }

        try {
            BigDecimal major = new BigDecimal(normalized);
            return major.movePointRight(decimals).setScale(0, RoundingMode.HALF_UP).longValueExact();
        } catch (RuntimeException ex) {
            return null;
        }
    }

    public static int fractionDigits(String currencyCode) {
        if (currencyCode == null || currencyCode.isBlank()) return 2;
        try {
            int digits = Currency.getInstance(currencyCode.trim().toUpperCase(Locale.ROOT)).getDefaultFractionDigits();
            return Math.max(0, digits);
        } catch (IllegalArgumentException ex) {
            return 2;
        }
    }

    private String toJson(Object value) {
        try {
            return objectMapper.writeValueAsString(value);
        } catch (JsonProcessingException e) {
            return "{}";
        }
    }

    public record NormalizedReceiptResult(
            String merchantName,
            String receiptDateTime,
            String currencyCode,
            Long totalAmountMinor,
            Long subtotalAmountMinor,
            Long taxAmountMinor,
            Long discountAmountMinor,
            String paymentMethod,
            String lineItemsJson,
            String fieldConfidenceJson,
            String warningsJson
    ) { }
}
