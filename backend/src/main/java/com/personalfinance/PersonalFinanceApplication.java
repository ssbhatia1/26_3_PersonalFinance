package com.personalfinance;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import com.personalfinance.common.config.JwtSecurityProperties;

/**
 * Entry point for the optional Personal Finance synchronization backend scaffold.
 */
@SpringBootApplication
@EnableConfigurationProperties(JwtSecurityProperties.class)
public class PersonalFinanceApplication {

    public static void main(String[] args) {
        SpringApplication.run(PersonalFinanceApplication.class, args);
    }
}
