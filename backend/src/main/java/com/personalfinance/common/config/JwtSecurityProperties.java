package com.personalfinance.common.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

import java.time.Duration;

@ConfigurationProperties(prefix = "app.security")
public record JwtSecurityProperties(
        String jwtSecretBase64,
        Duration accessTokenTtl,
        Duration refreshTokenTtl
) {
    public JwtSecurityProperties {
        if (accessTokenTtl == null || accessTokenTtl.isZero() || accessTokenTtl.isNegative()) {
            throw new IllegalArgumentException("app.security.access-token-ttl must be positive");
        }
        if (refreshTokenTtl == null || refreshTokenTtl.isZero() || refreshTokenTtl.isNegative()) {
            throw new IllegalArgumentException("app.security.refresh-token-ttl must be positive");
        }
    }
}
