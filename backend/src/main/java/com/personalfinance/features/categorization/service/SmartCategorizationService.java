package com.personalfinance.features.categorization.service;

import com.personalfinance.features.categorization.dto.CategorizationDtos.SuggestRequest;
import com.personalfinance.features.categorization.dto.CategorizationDtos.SuggestResponse;
import com.personalfinance.features.categorization.dto.CategorizationDtos.Suggestion;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;

import java.util.ArrayList;
import java.util.Locale;
import java.util.List;

@Service
public class SmartCategorizationService {
    private final JdbcTemplate jdbc;

    public SmartCategorizationService(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public SuggestResponse suggest(String ownerId, SuggestRequest request) {
        String search = normalizeSearch(
                request.merchant(),
                request.description(),
                request.referenceNumber());
        if (search.isBlank()) return new SuggestResponse(java.util.List.of(), false);

        ArrayList<Suggestion> suggestions = new ArrayList<>();
        jdbc.query("""
                select c.id, c.name, count(*) as match_count
                from transactions t
                join categories c on c.id = t.category_id and c.owner_id = t.owner_id
                where t.owner_id = ? and t.deleted_at is null
                  and (
                    lower(coalesce(t.payee_payer, '')) like ?
                    or lower(coalesce(t.description, '')) like ?
                  )
                  and c.deleted_at is null
                group by c.id, c.name
                order by match_count desc, c.name asc
                limit 5
                """, rs -> {
                    while (rs.next()) {
                        long count = rs.getLong("match_count");
                        double confidence = Math.min(0.95, 0.55 + (count * 0.10));
                        suggestions.add(new Suggestion(
                                rs.getString("id"),
                                rs.getString("name"),
                                confidence,
                                "Matched " + count + " prior owner-scoped transaction(s)",
                                true));
                    }
                }, ownerId, "%" + search + "%", "%" + search + "%");
        return new SuggestResponse(List.copyOf(suggestions), false);
    }

    private String normalizeSearch(String... values) {
        for (String value : values) {
            if (value != null && !value.trim().isBlank()) {
                return value.trim().toLowerCase(Locale.ROOT)
                        .replaceAll("[^a-z0-9 ]", "");
            }
        }
        return "";
    }
}
