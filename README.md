# Phone Troubleshooter (iOS)

A native SwiftUI app that helps non-technical users — especially people aged 50+ —
fix common phone problems. The user describes a problem in plain language (typed or
spoken), the app asks a backend ML service to diagnose it, and then walks the user
through the fix **one step at a time**, confirming at the end whether the problem is
resolved.

> Design goal: large text, one action per screen, no jargon, and a calm guided flow
> rather than a wall of search results.

---

## Table of contents

- [What the app does](#what-the-app-does)
- [Workflow](#workflow)
- [Architecture](#architecture)
- [Project structure](#project-structure)
- [Backend API contract](#backend-api-contract)
- [Requirements](#requirements)
- [Getting started](#getting-started)
- [Features](#features)
- [Testing](#testing)
- [Known limitations & next steps](#known-limitations--next-steps)

---

## What the app does

1. **Describe the problem** — type it or hold the mic to dictate (e.g. *"my wifi stopped working"*).
2. **Diagnose** — the text is sent to a FastAPI ML backend (`/diagnose`) which returns a
   ranked list of likely *causes*, each with a yes/no *check*, iOS *steps*, and a *verify* question.
3. **Guide** — for each cause the app asks the check question; if it applies, it shows the
   repair steps one at a time, then asks whether the problem is fixed.
4. **Resolve or escalate** — on success it shows a "Problem Solved" screen. If no cause
   resolves the issue, it shows an escalation screen with an official support link.
5. **Remember** — every diagnosis is logged locally (SQLite) so the user can review their
   **History** and see **Analytics** (success rate, common issues, trends over time).

---

## Workflow

The app is a **state machine** (`FlowState` in
[`FlowTroubleshootFlowView.swift`](phoneTroubleshoot/Application/FlowTroubleshootFlowView.swift)).
Each box below is one full screen; the user only ever sees one at a time.

```
                         ┌─────────┐
                         │  idle   │  ← describe problem (text or voice)
                         │         │     + backend status badge + History button
                         └────┬────┘
                              │ submit
                              ▼
                         ┌─────────┐
                         │ loading │  ── error ──▶ ┌────────┐
                         └────┬────┘                │ error  │──▶ Try Again ─┐
                              │ /diagnose response   └────────┘              │
                              ▼                                              │
                  needs_clarification? ── yes ──────────────┐               │
                              │ no                           ▼               │
                              ▼                         ┌──────────┐         │
                  ┌────────────────────┐  no match      │ fallback │         │
            ┌────▶│   checkQuestion    │───────────┐    │(escalate)│         │
            │     │ "Does this apply?" │           │    └────┬─────┘         │
            │     └─────────┬──────────┘           │         │ Start Over    │
            │       yes     │                      │         ▼               │
            │               ▼                      │     ┌────────┐          │
            │     guide?  ┌──────────┐  escalate   │     │  idle  │◀─────────┘
            │     ┌──────▶│  steps   │──────┐      │     └────────┘
            │     │       │ (1 of N) │      │      │
            │     │       └────┬─────┘      │      │ all causes
            │     │   next step│ last step  │      │ exhausted
            │     │            ▼            ▼      │
            │     │        ┌────────┐  ┌──────────┘
            │     │        │ verify │
            │     │        │"Fixed?"│
            │     │        └──┬──┬──┘
            │  not fixed      │  │ fixed
            └─────────────────┘  ▼
            (try next cause)  ┌────────┐
                              │  done  │  "Problem Solved!" ──▶ Start Over
                              └────────┘
```

**Persistence happens at two points:** the query (with predicted intent + confidence) is
saved when `/diagnose` returns, and it is marked *successful* when the user confirms the
fix worked on the `verify` screen. That data powers the History and Analytics screens.

---

## Architecture

A light **MVVM** layout. SwiftUI views are driven by a single `@MainActor` view model
that owns the `FlowState` and coordinates the network, persistence, and speech services.

```
 View (SwiftUI)            ViewModel                 Services
 ───────────────           ───────────────           ─────────────────────────────
 TroubleshootFlowView ───▶ TroubleshootFlow  ──────▶ DiagnoseService   (REST /diagnose, /health)
   CheckQuestionView       ViewModel          ──────▶ QueryHistoryDatabase (SQLite)
   StepByStepView                             ──────▶ SpeechRecognizer  (Speech + AVAudioEngine)
   VerifyView / DoneView
   FallbackView            Models: DiagnoseResponse · Symptom · Cause · Fallback
   EnhancedInputView
 QueryHistoryView / QueryAnalyticsView ─────▶ QueryHistoryDatabase
```

Key types:

| Type | File | Responsibility |
|---|---|---|
| `TroubleshootFlowView` / `TroubleshootFlowViewModel` | `FlowTroubleshootFlowView.swift` | Screen routing + flow state machine |
| `DiagnoseService` | `NetworkDiagnoseService.swift` | Calls the backend; maps errors to `APIError` |
| `DiagnoseResponse`, `Cause`, `Fallback` | `ModelsDiagnoseModels.swift` | Codable backend contract |
| `EnhancedInputView` | `EnhancedInputView.swift` | Text field + hold-to-talk mic |
| `SpeechRecognizer` | `SpeechRecognizer.swift` | On-device speech-to-text |
| `QueryHistoryDatabase` | `DatabaseQueryHistoryDatabase.swift` | SQLite logging + stats |
| `QueryHistoryView`, `QueryAnalyticsView` | `Views*.swift` | History list + Swift Charts analytics |
| `AppTheme`, `LinkLookupResolver` | `Shared*.swift` | 50+ design system, support-URL map |

---

## Project structure

```
phoneTroubleshoot/
├── Application/
│   ├── phoneTroubleshootApp.swift          # @main entry point
│   ├── FlowTroubleshootFlowView.swift      # State machine + view model
│   ├── FlowCheckQuestionView.swift         # "Does this apply?" yes/no
│   ├── FlowStepByStepView.swift            # One repair step per screen
│   ├── FlowVerifyView.swift                # "Did it work?"
│   ├── FlowDoneView.swift                  # Success screen
│   ├── FlowFallbackView.swift              # Escalation + Safari support link
│   ├── EnhancedInputView.swift             # Text + voice input
│   ├── ModelsDiagnoseModels.swift          # Codable models
│   ├── NetworkDiagnoseService.swift        # Backend client + APIError
│   ├── DatabaseQueryHistoryDatabase.swift  # SQLite store + stats
│   ├── ViewsQueryHistoryView.swift         # History screen
│   ├── ViewsQueryAnalyticsView.swift       # Analytics (Swift Charts)
│   ├── SharedAppTheme.swift                # Typography/colors/buttons for 50+
│   └── SharedLinkLookupResolver.swift      # link_lookup → official URL
├── Service/
│   └── SpeechRecognizer.swift              # Speech-to-text
└── Resource/
    └── Assets.xcassets
```

---

## Backend API contract

Base URL is configured in `NetworkDiagnoseService.swift` (`baseURL`).

### `POST /diagnose`

Request:
```json
{ "text": "my wifi is not working", "os": "ios", "include_alternatives": true }
```

Response (abridged):
```json
{
  "predicted_intent": "no_internet",
  "confidence": 0.97,
  "needs_clarification": false,
  "symptom": {
    "id": "no_internet",
    "classifier_intent": "NO_INTERNET",
    "causes": [
      {
        "cause": "airplane_mode",
        "action_type": "guide",
        "build_phase": 1,
        "check": "Do you see an airplane icon at the top?",
        "steps": { "ios": ["Swipe down from the top-right.", "Turn off airplane mode."] },
        "verify": "Can a webpage load now?",
        "os": ["ios"]
      }
    ],
    "fallback": {
      "action_type": "escalate",
      "message": "Ask a trusted person to check the router or carrier signal.",
      "link_lookup": "carrier_support_by_region"
    }
  },
  "alternatives": []
}
```

- Only causes whose `os` is `null` or contains `"ios"` are shown.
- `action_type` is `"guide"` (has steps) or `"escalate"` (jump to the fallback message).
- `link_lookup` is resolved to an official URL by `LinkLookupResolver`.

### `GET /health`

Returns `{"status":"ok","model_loaded":true,...}`. Used for the idle-screen status badge.
The backend runs on a free tier and can **cold-start for ~30s**, which the badge warns about.

---

## Requirements

- **iOS 16.0+** (deployment target; app and test targets)
- Xcode 16+ / Swift 5.9+
- Microphone & Speech Recognition permissions (declared in build settings:
  `NSMicrophoneUsageDescription`, `NSSpeechRecognitionUsageDescription`)

---

## Getting started

```bash
git clone <repository-url>
cd phoneTroubleshoot
open phoneTroubleshoot.xcodeproj
```

1. Set the backend URL in `NetworkDiagnoseService.swift` if you are not using the default.
2. Select an iOS 16+ simulator or device.
3. Build & run (⌘R). Voice input requires a real device or a simulator with a working mic.

---

## Features

- **Voice or text input** with a hold-to-talk mic and live transcript.
- **Guided, one-step-at-a-time** troubleshooting with large, high-contrast UI.
- **Backend status badge** that warns about the free-tier cold start.
- **Escalation** to official Apple/carrier support via an in-app Safari sheet.
- **History** of past problems with resolved/unresolved status.
- **Analytics** (Swift Charts): success rate over time, query frequency, and top issues.
- **Clean Up tab**: live storage breakdown, app-cache clearing, Photos cleanup (large videos/photos, duplicates, screenshots), and folder-based large-file deletion.
- **Safety tab**: a 0–100 **Security Score** ring from a real device checkup (passcode, biometrics, integrity), a Wi-Fi **speed test** with VPN status, and an on-device **"Is this a scam?" analyzer** giving plain-language verdicts on pasted messages and links.

---

## Testing

Unit tests (Swift Testing) live in `phoneTroubleshootTests/` and cover the **pure logic**:

- `/diagnose` JSON decoding and snake_case mapping
- iOS step-filtering rules (`Cause.appliesToiOS`, `Cause.iosSteps`)
- support-link resolution (`LinkLookupResolver`)
- stats formatting (`QueryStats`)

Run them with:

```bash
xcodebuild test -scheme phoneTroubleshoot \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:phoneTroubleshootTests
```

UI, speech, networking, and SQLite are intentionally **not** unit-tested — they depend on
simulator services and are better covered by integration/UI tests.

---

## API evaluation harness (DEBUG)

A built-in QA tool for grading the `/diagnose` API against a fixed dataset. It is only
visible in **DEBUG** builds, via the checklist icon on the idle screen.

**Dataset** — bundle a `eval_queries.json` file (in `phoneTroubleshoot/Resource/`) shaped as:

```json
[
  { "id": 1, "query_text": "my wifi keeps disconnecting", "true_intent": "no_internet" },
  { "id": 2, "query_text": "battery drains very fast",     "true_intent": "battery_drain" }
]
```

`true_intent` is optional. A 3-row placeholder ships in the repo — replace its contents
with your ~50 rows (same filename, so no Xcode project changes are needed).

**Workflow** — open the harness, tap a query → **Run /diagnose** → the screen shows the raw
`predicted_intent`, `confidence`, `needs_clarification`, and the derived `route`
(`keyword` when `confidence == 1.0`, else `classifier`). You then grade *Understood the
problem?* and *Were the steps right?*, optionally entering the correct intent and notes, and
**Save**. Re-running a query updates the same row (upsert on `id`).

**Storage** — graded rows go to the `eval_results` table (separate from `query_history`):

| column | meaning |
|---|---|
| `id` | dataset row number (1..N), primary key |
| `query_text` | the query sent |
| `true_intent` | expected intent (from the dataset) |
| `predicted_intent`, `confidence` | straight from the API response |
| `detect_ok` | 1 if it understood the problem, else 0 |
| `correct_intent` | what it should have been (only when `detect_ok = 0`) |
| `suggestion_ok` | 1 if the fix/steps were right, else 0 |
| `needs_clarification` | copied from the response (0/1) |
| `route` | `keyword` if `confidence == 1.0`, else `classifier` |
| `notes` | free-text |

**Pulling the data** — the harness footer shows the on-disk SQLite path
(`…/Documents/query_history.sqlite`). On the simulator, open it directly; on device, use
*Xcode → Devices & Simulators → download container*. Then:

```sql
SELECT route, COUNT(*) AS n,
       AVG(detect_ok)     AS detect_acc,
       AVG(suggestion_ok) AS fix_acc
FROM eval_results GROUP BY route;
```

## Known limitations & next steps

- Support URLs in `LinkLookupResolver` are hardcoded; production should fetch them from a
  remote config keyed on `Locale.current.region`.
- `QueryHistoryDatabase` uses the raw SQLite C API; a future migration to SwiftData/GRDB
  would remove a lot of boilerplate.
- No retry/back-off UI for the backend cold start beyond the "Try Again" button.
- Localization: copy is currently English-only.
