# REST API contract

The API as Activity 3, Part D specifies it, and as it is actually implemented.
`backend/e2e_test.py` asserts every row below - section numbers in brackets.

Base URL: `http://127.0.0.1:8000` locally, `https://<service>` on Cloud Run.
Every authenticated route takes `Authorization: Bearer <JWT>`.

Only `farmer` and `admin` are supported. The retired `staff`, `buyer`, and
`extension_worker` roles are rejected at login and on assignment, are not
returned by `/api/roles`, and cannot authorize any endpoint. Older role rows are
removed by `database/migrations/0005_remove_retired_roles.sql` when no account
references them; a referenced row is retained for manual handling but remains
unusable. Historical `user_role` values in activity logs are display-only.

## Contract worksheet

| # | Use case | Method | Endpoint | Auth / role | Request | Response / status | Check |
|---|---|---|---|---|---|---|---|
| 1 | Log in | POST | `/api/auth/login` | Public | `{email, password}` | `200 {token, user}` / `401` | [4] |
| 2 | Get current profile | GET | `/api/auth/profile` | Any authenticated role | JWT header | `200 {user}` / `401` | [14] |
| 3 | Update profile | PUT | `/api/auth/profile` | Any authenticated role | `{full_name, contact, email}` | `200 {user}` / `400` | [14] |
| 4 | Submit classification | POST | `/api/classify` | `farmer`, `admin` | multipart `file` + `batch_name` + `notes` | `200 {class, confidence, quality_notes, recommendation, ai_engine}` / `422` | [5][10] |
| 5 | List batch history | GET | `/api/batches` | Any authenticated role, filtered by role | `?farmer_id=&start_date=&end_date=` | `200 [batch]` / `401` | [7][15] |
| 6 | Get batch detail | GET | `/api/batches/{id}` | Owner, `admin` | path `id` | `200 {batch, records}` / `404` | [15] |

### 1. `POST /api/auth/login`

```jsonc
// request
{ "email": "rico@example.com", "password": "password123" }

// 200
{ "status": "success", "token": "<jwt>", "user": { "id": 3, "full_name": "...",
  "email": "...", "role": "farmer" } }

// 401
{ "detail": "Incorrect email or password." }
```

### 2. `GET /api/auth/profile`

```jsonc
// 200
{ "status": "success", "user": { "id": 3, "full_name": "...", "email": "...",
  "role": "farmer", "contact": "", "created_at": "..." } }

// 401  no/expired/revoked token
```

`contact` is the "contact info" column the worksheet's request data names.

### 3. `PUT /api/auth/profile`

```jsonc
// any subset - a field left out is left alone, never blanked
{ "full_name": "Rico D. Respecia", "contact": "+63 917 000 1234" }

// 200  the refreshed user
// 400  empty name, or an email another account already holds
```

The body has **no `role` field on purpose.** Re-pointing an account is
`PATCH /api/admin/users/{id}` and an administrator's call alone, so a
self-service edit cannot be used to escalate. [14] asserts this.

### 4. `POST /api/classify`

```
Content-Type: multipart/form-data
file        - jpg/png, <= 10 MB
batch_name  - optional, <= 80 chars; opening one is what makes it transactional
notes       - optional, <= 500 chars
```

| Status | Meaning | Client's offline queue |
|---|---|---|
| `200` | `{status, id, batch_id, filename, predicted_class, confidence, quality_notes, recommendation, image_url, engine}` | — |
| `401` / `403` | Not logged in / role may not classify | Not queued |
| **`422`** | Photo is not a usable image: wrong type, empty, over 10 MB, or undecodable | **Not queued** - replaying identical bytes cannot help |
| **`502`** | CNN service answered with an error or a malformed payload | **Queued** - transient |
| **`503`** | CNN service unreachable | **Queued** - transient |

The 422/502/503 split is the contract the client's retry policy keys off
(`lib/providers/pending_uploads.dart`). Part D states 422 as this endpoint's single
failure code; the 5xx codes are the document's "network downtime during upload"
case from Part I.

`quality_notes` and `recommendation` are text guidance only. They are produced
by the FastAPI backend with Groq `openai/gpt-oss-20b` when `GROQ_API_KEY` is
configured, otherwise by the rule-based engine. `ai_engine` is either the Groq
model id or `rule_based_fallback`. Groq receives CNN classification metadata
only; it never sees the photo and cannot change `predicted_class` or
`confidence`.

### 4a. Draft flow used by the Farmer dashboard

`POST /api/analyze` has the same multipart input as `/api/classify`, but saves a
draft immediately with rule-based notes and returns `draft_id`. The backend then
generates Groq guidance in the background. The client polls
`GET /api/analysis-draft/{draft_id}` until `ai_ready` is true, then calls
`POST /api/submit-analysis` to persist the result without running CNN or AI
again. If Groq fails or no key is configured, `ai_engine` stays
`rule_based_fallback` and the same response keys remain available.

### 5. `GET /api/batches`

Query parameters, as the worksheet names them:

| Parameter | Effect |
|---|---|
| `farmer_id` | Only that farmer's batches. The shared-history `admin` role may use it; a farmer may only pass its own id, otherwise `403`. |
| `start_date` | Inclusive lower bound, `YYYY-MM-DD`. |
| `end_date` | Inclusive upper bound, `YYYY-MM-DD`. |

A farmer is pinned to its own rows regardless of what it passes. Malformed or
backwards date ranges answer `400`.

```jsonc
// 200
{ "status": "success", "count": 15, "scope": "all",
  "filters": { "farmer_id": null, "start_date": "2026-10-01", "end_date": "2026-10-15" },
  "data": [ { "id": 27, "farmer_id": 3, "name": "...", "status": "Classified",
              "farmer": "...", "record_count": 1, "latest_stage": "well_fermented",
              "latest_confidence": 0.34, "latest_filename": "..." } ] }
```

`farmer_id` (not `user_id`) is Part E's column name. See [15].

### 6. `GET /api/batches/{id}`

```jsonc
// 200
{ "status": "success",
  "batch": { "id": 27, "farmer_id": 3, "name": "...", "record_count": 1,
             "records": [ { "id": 41, "filename": "...",
                            "predicted_class": "well_fermented",
                            "confidence": 0.34, "recommendation": "...",
                            "created_at": "...", "notes": "...",
                            "quality_notes": "...", "image_url": "/uploads/...",
                            "engine": "heuristic" } ] } }

// 403  another farmer's batch
// 404  no such id
```

## Remediation notes (security/deployment)

- **CORS:** Backend and CNN CORS are configured by environment variables (`CACAO_CORS_ORIGINS`, `CACAO_CORS_ORIGIN_REGEX`, `CACAO_CNN_CORS_ORIGINS`). Wildcard origins with credentials are not used.
- **Uploads:** Classification and profile picture uploads are validated by actual file content (magic bytes + image parsing), restricted to JPG/PNG, and size-limited. Failed classification/analyze uploads are cleaned up when not persisted.
- **CNN health:** `/health` on the CNN service reports active engine and readiness. Missing/unloadable required CNN model does not report production CNN as ready. Heuristic fallback is only allowed when `CACAO_ALLOW_HEURISTIC_FALLBACK=true` is explicitly set for non-production scenarios.
