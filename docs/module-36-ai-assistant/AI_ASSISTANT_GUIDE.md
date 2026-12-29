# Module #36 — AI Financial Assistant Guide

## 1. Architecture Overview
Module #36 implements a **backend-only Google Gemini integration** paired with a **local-first Flutter interface**:
- **Deterministic Fact Aggregation (`FinancialFactToolService`)**: Computes all monetary totals in integer minor units grouped strictly by ISO 4217 currency from authenticated PostgreSQL records (`accounts`, `transactions`, `categories`, `budgets`, `recurring_transactions`, `loans`, `financial_goals`).
- **Backend Gemini Provider (`GeminiAiProvider`)**: Sends only minimized aggregated financial JSON and sanitized user questions to Google Gemini's `generateContent` API using the `x-goog-api-key` header. Never exposes API keys to Flutter or logs.
- **Fail-Closed Behavior**: When `GEMINI_API_KEY` is missing or blank, the backend reports `AI_PROVIDER_UNCONFIGURED` and returns deterministic factual summaries rather than fabricated AI prose.
- **Flutter Local-First UI (`features/ai_assistant`)**: Connects to `/api/v1/assistant/**` when linked and online, caches conversations in SQLite v18 (`ai_conversations`, `ai_messages`), and provides explicit Retry and local deterministic offline fallback when disconnected.

## 2. Environment Variables & Configuration
Configure in `backend/.env` (never commit `.env` or hardcode keys):
```env
GEMINI_API_KEY=replace_with_newly_generated_gemini_api_key
GEMINI_MODEL=gemini-flash-latest
GEMINI_API_BASE_URL=https://generativelanguage.googleapis.com
GEMINI_CONNECT_TIMEOUT_MS=5000
GEMINI_RESPONSE_TIMEOUT_MS=15000
GEMINI_MAX_RETRIES=1
```

## 3. Authenticated API Endpoints
All endpoints require `Authorization: Bearer <jwt>` and derive `ownerId` exclusively from `CurrentUserContext`:

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/api/v1/assistant/provider-status` | Returns provider configuration status (`ready` vs `AI_PROVIDER_UNCONFIGURED`), model name, and rate limit |
| `GET` | `/api/v1/assistant/insights` | Generates financial insights for optional `periodStart`, `periodEnd`, `currencyCode` |
| `POST` | `/api/v1/assistant/messages` | Sends a financial question and returns conversation, user message, and assistant response |
| `GET` | `/api/v1/assistant/conversations` | Lists conversations owned by the authenticated user |
| `GET` | `/api/v1/assistant/conversations/{id}` | Retrieves messages for a user-owned conversation |
| `DELETE` | `/api/v1/assistant/conversations/{id}` | Soft-deletes a user-owned conversation |

### Example Request (`POST /api/v1/assistant/messages`)
```json
{
  "question": "How much did I spend this month?",
  "periodStart": "2026-12-01",
  "periodEnd": "2026-12-31",
  "currencyCode": "INR"
}
```

### Example Response (`200 OK`)
```json
{
  "success": true,
  "message": "Assistant response generated",
  "data": {
    "conversation": { "id": "conv-1", "title": "How much did I spend this month?" },
    "assistantMessage": {
      "role": "assistant",
      "providerName": "gemini",
      "providerStatus": "completed",
      "contentText": "You spent 800.00 INR...",
      "promptTokens": 40,
      "completionTokens": 12
    }
  }
}
```

## 4. Privacy, Security & Error Codes
- **No PII/Secrets Sent**: Passwords, hashes, JWTs, refresh tokens, and other users' records are never sent to Gemini.
- **Prompt Injection Guard**: Control characters are stripped and injection patterns (`ignore previous instructions`, `reveal secret`, `other user`, `execute transfer`) are refused before calling Gemini.
- **Read-Only Guarantee**: The assistant never executes transactions, transfers, loan repayments, or budget edits.
- **Error / Status Codes**:
  - `AI_PROVIDER_UNCONFIGURED`: `GEMINI_API_KEY` is missing on the backend.
  - `AI_PROVIDER_AUTH_FAILED`: Gemini rejected the API key (HTTP 401/403).
  - `400 VALIDATION_ERROR`: Blank question, invalid currency filter, or rate limit exceeded (`app.ai.rate-limit-per-minute`).
  - `404 NOT_FOUND`: Conversation not found or owned by another user.

## 5. Testing
- **Backend unit tests (mocked `HttpClient`)**:
  `mvn.cmd -f backend/pom.xml -o test "-Dtest=AiAssistantServiceTest,GeminiAiProviderTest"`
- **Flutter unit & widget tests (mocked HTTP + in-memory SQLite)**:
  `flutter.bat test --no-pub --concurrency=1 test/module36_ai_assistant_test.dart`
