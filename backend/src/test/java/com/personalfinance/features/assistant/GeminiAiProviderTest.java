package com.personalfinance.features.assistant;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.features.assistant.provider.AiProviderBlockedException;
import com.personalfinance.features.assistant.provider.AiProviderResponse;
import com.personalfinance.features.assistant.provider.GeminiAiProvider;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.net.http.HttpTimeoutException;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

class GeminiAiProviderTest {
    private final ObjectMapper mapper = new ObjectMapper();

    @Test
    void missingApiKeyFailsClosedWithUnconfiguredCode() {
        HttpClient client = mock(HttpClient.class);
        GeminiAiProvider provider = new GeminiAiProvider(
                "gemini", "gemini-2.5-flash", "", "https://generativelanguage.googleapis.com",
                5000, 15000, 512, 1, mapper, client);

        assertThat(provider.isConfigured()).isFalse();
        assertThat(provider.providerName()).isEqualTo("unconfigured");

        assertThatThrownBy(() -> provider.synthesize("sys", "How much did I spend?", "{}"))
                .isInstanceOf(AiProviderBlockedException.class)
                .hasMessageContaining("AI_PROVIDER_UNCONFIGURED");
        verifyNoInteractions(client);
    }

    @Test
    @SuppressWarnings("unchecked")
    void synthesizesGeminiResponseAndUsesHeaderInsteadOfUrlQueryKey() throws Exception {
        HttpClient client = mock(HttpClient.class);
        HttpResponse<String> okResponse = mock(HttpResponse.class);
        when(okResponse.statusCode()).thenReturn(200);
        when(okResponse.body()).thenReturn("""
                {
                  "candidates": [
                    {
                      "content": {
                        "parts": [{"text": "You spent 250.00 INR this month."}]
                      }
                    }
                  ],
                  "usageMetadata": {
                    "promptTokenCount": 55,
                    "candidatesTokenCount": 14
                  }
                }
                """);
        when(client.send(any(HttpRequest.class), any(HttpResponse.BodyHandler.class))).thenReturn(okResponse);

        GeminiAiProvider provider = new GeminiAiProvider(
                "gemini", "gemini-2.5-flash", "test-only-key", "https://generativelanguage.googleapis.com",
                5000, 15000, 512, 1, mapper, client);

        assertThat(provider.isConfigured()).isTrue();
        AiProviderResponse result = provider.synthesize("Read-only rules", "How much did I spend?", "{\"expense\":25000}");

        assertThat(result.providerName()).isEqualTo("gemini");
        assertThat(result.contentText()).contains("250.00 INR");
        assertThat(result.promptTokens()).isEqualTo(55);
        assertThat(result.completionTokens()).isEqualTo(14);

        ArgumentCaptor<HttpRequest> captor = ArgumentCaptor.forClass(HttpRequest.class);
        verify(client).send(captor.capture(), any());
        assertThat(captor.getValue().uri().toString())
                .isEqualTo("https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent");
        assertThat(captor.getValue().headers().firstValue("x-goog-api-key")).contains("test-only-key");
    }

    @Test
    @SuppressWarnings("unchecked")
    void authFailureThrowsBlockedWithoutRetryingAndTimeoutsRetryOnce() throws Exception {
        HttpClient client = mock(HttpClient.class);
        HttpResponse<String> authFail = mock(HttpResponse.class);
        when(authFail.statusCode()).thenReturn(401);
        when(client.send(any(HttpRequest.class), any(HttpResponse.BodyHandler.class))).thenReturn(authFail);

        GeminiAiProvider provider = new GeminiAiProvider(
                "gemini", "gemini-2.5-flash", "bad-key", "https://generativelanguage.googleapis.com",
                5000, 15000, 512, 1, mapper, client);

        assertThatThrownBy(() -> provider.synthesize("sys", "q", "{}"))
                .isInstanceOf(AiProviderBlockedException.class)
                .hasMessageContaining("authentication failed");
        verify(client, times(1)).send(any(), any());

        HttpClient timeoutClient = mock(HttpClient.class);
        when(timeoutClient.send(any(HttpRequest.class), any(HttpResponse.BodyHandler.class)))
                .thenThrow(new HttpTimeoutException("timed out"));

        GeminiAiProvider timeoutProvider = new GeminiAiProvider(
                "gemini", "gemini-2.5-flash", "test-key", "https://generativelanguage.googleapis.com",
                5000, 15000, 512, 1, mapper, timeoutClient);

        assertThatThrownBy(() -> timeoutProvider.synthesize("sys", "q", "{}"))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("timed out");
        verify(timeoutClient, times(2)).send(any(), any());
    }
}
