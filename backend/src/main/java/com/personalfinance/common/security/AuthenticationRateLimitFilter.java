package com.personalfinance.common.security;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.common.response.ApiErrorResponse;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;
import java.time.Duration;
import java.time.Instant;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;

@Component
public class AuthenticationRateLimitFilter extends OncePerRequestFilter {
    private static final int REQUEST_LIMIT = 10;
    private static final Duration WINDOW = Duration.ofMinutes(5);
    private static final int MAX_TRACKED_CLIENTS = 20_000;

    private final ConcurrentHashMap<String, Window> windows = new ConcurrentHashMap<>();
    private final AtomicLong requestCount = new AtomicLong();
    private final ObjectMapper objectMapper;

    public AuthenticationRateLimitFilter(ObjectMapper objectMapper) {
        this.objectMapper = objectMapper;
    }

    @Override
    protected boolean shouldNotFilter(HttpServletRequest request) {
        String path = request.getRequestURI();
        return !(path.equals("/api/v1/auth/register")
                || path.equals("/api/v1/auth/login")
                || path.equals("/api/v1/auth/refresh"));
    }

    @Override
    protected void doFilterInternal(
            HttpServletRequest request, HttpServletResponse response, FilterChain filterChain)
            throws ServletException, IOException {
        String clientKey = request.getRemoteAddr() + ":" + request.getRequestURI();
        Instant now = Instant.now();
        if (!windows.containsKey(clientKey) && windows.size() >= MAX_TRACKED_CLIENTS) {
            response.setStatus(429);
            response.setHeader("Retry-After", Long.toString(WINDOW.toSeconds()));
            response.setContentType(MediaType.APPLICATION_JSON_VALUE);
            objectMapper.writeValue(response.getOutputStream(), ApiErrorResponse.of(
                    429, "RATE_LIMITED", "Authentication rate limiter is at capacity", request.getRequestURI()));
            return;
        }
        Window window = windows.compute(clientKey, (key, current) ->
                current == null || current.startedAt.plus(WINDOW).isBefore(now)
                        ? new Window(now, 1)
                        : new Window(current.startedAt, current.count + 1));
        if (requestCount.incrementAndGet() % 1024 == 0) {
            windows.entrySet().removeIf(entry -> entry.getValue().startedAt.plus(WINDOW).isBefore(now));
        }
        if (window.count > REQUEST_LIMIT) {
            response.setStatus(429);
            response.setHeader("Retry-After", Long.toString(
                    Math.max(1, Duration.between(now, window.startedAt.plus(WINDOW)).toSeconds())));
            response.setContentType(MediaType.APPLICATION_JSON_VALUE);
            objectMapper.writeValue(response.getOutputStream(), ApiErrorResponse.of(
                    429, "RATE_LIMITED", "Too many authentication attempts", request.getRequestURI()));
            return;
        }
        filterChain.doFilter(request, response);
    }

    private record Window(Instant startedAt, int count) {
    }
}
