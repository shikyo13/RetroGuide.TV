# RetroGuide.TV 1.12.0 attribution service

StoreKit controls Pro ownership. The optional FastAPI service records acquisition, usage and purchase facts. The app can restore Pro without a measurement receipt. A separate private app serves aggregate reports from a database copy.

## Deployment

Python 3.13 uses the pinned libraries in `requirements.txt`. `requirements-dev.txt` includes pytest. `attribution/config.py` 5-21 holds product and organization identifiers. Each Apple-signed environment requires its own deployment and database.

| Setting | Meaning |
|---|---|
| ATTRIBUTION_DATABASE | Persistent SQLite file in a private writable directory. The dashboard receives an independent snapshot path. |
| APPLE_ROOT_CERTIFICATES | Protected directory of DER .cer roots from [Apple PKI](https://www.apple.com/certificateauthority/). The negative-test fixture is separate. |
| STORE_ENVIRONMENT | Production by default, or Sandbox. Local Xcode test signatures are outside this verifier. |
| APPLE_ADS_ACCOUNT_ID | Account for local ad report import. |
| APPLE_ADS_ACCESS_TOKEN_FILE | Protected reporting credential file. Mode 0600 and separate OAuth issuance and renewal. |

From `Services/Attribution` in an isolated environment, the ingestion startup commands are

```sh
python -m pip install -r requirements.txt
uvicorn attribution.api:create_app --factory --host 127.0.0.1 --port 8084 --no-access-log --limit-concurrency 32
```

The alternative `docker compose up --build -d` uses a persistent volume and read-only certificate mount. The supplied Compose definition selects Production explicitly, maps the loopback port to container port 8080 and limits CPU and memory. A separate Sandbox configuration must change both environment and storage. Source references are Dockerfile 1-10 and compose.yaml 1-20.

The public HTTPS reverse proxy fronts only ingestion, with request rate limits and a 96 KiB body limit matching `attribution/limits.py` 10-31. Access logs must exclude request bodies, installation identifiers and authorization headers. The database, backups, private dashboard and reporting credentials remain outside that route. App Store Server Notifications V2 use the Apple notification endpoint below.

## HTTP contract

All POST bodies are JSON with explicit fields. Installation routes require the installation's bearer credential. The app stores its random identity separately in Keychain. The API validates signed app or purchase data independently. Request validation failures omit submitted values. Source is `attribution/api.py` 15-126, `apple.py` 9-43 and `database.py` 61-117.

| Method and path | Input | Result |
|---|---|---|
| GET /health | None | Status and environment only. No certificate, database write or report freshness test. |
| POST /v1/installations/{identifier} | UUID path, signedAppTransaction, optional attributionToken | accepted and attributionResolved. Registration can succeed before attribution completes. |
| POST /v1/installations/{identifier}/purchases | signedTransaction | accepted after verification and persistence. Attribution uses the signed account or app identity. |
| POST /v1/installations/{identifier}/usage | platform, version, 1 to 50 events, optional os, storefront and language | accepted count after validation. Unknown events can be dropped from a successful batch. |
| POST /v1/notifications/apple | signedPayload | Verified outer notification and any nested transaction. Notification ID deduplicates transaction updates. |

The service distinguishes missing credentials (401), identity mismatch (403), reused acquisition token (409), oversized body (413), validation or verification failure (422) and attribution exchange unavailability (503). The app rejects redirects and limits responses to 4,096 bytes.

The iOS client can exchange AdServices data after initial registration. A matching signed app identity and one eligible campaign can connect an Apple TV sale to acquisition. Missing or ambiguous links remain unattributed. Registration and exchange are separate to keep an ad service outage from blocking purchases.

## Delivery and storage

`App/Services/Purchases/AttributionDelivery.swift` 40-93 and 130-160 retries bounded work. Core `Attribution/PurchaseOutbox.swift` 20-90 keeps up to 64 records with four delivery attempts per run. A purchase response of 413 or 422 removes the matching record. The server currently converts every transaction verification exception to 422. A temporary verifier error can therefore lose measurement data. A new enqueue during the final drain can wait for a later activation.

Core `Attribution/UsageLedger.swift` 7-90 holds up to 200 pending records in batches of 50. HTTP 400, 404, 409, 413 and 422 can discard a usage batch. A successful HTTP reply does not guarantee acceptance of every event. `attribution/usage.py` 13-95 and 107-146 defines name, detail and day, allowed dimensions, the 14-day lookback and one-day future allowance. Events cover setup, player, tune and load durations, watch thresholds, purchases, rating prompts, crashes and hangs. Context can include storefront country, language and OS major version. Event payloads exclude media titles and server addresses.

SQLite uses WAL. `attribution/database.py` 10-60 stores installation and acquisition references, purchases keyed by environment and transaction, notification IDs and daily ad report snapshots. Newer signed purchase revisions update refund state and preserve a known price/currency pair when omitted. Usage is unique per installation, event name, detail and client day. Repeated actions and exact viewing sequences cannot be reconstructed. Receipt time applies to a batch. Retention and backup schedules are deployment decisions with no automatic expiry documented here.

## Reports and day boundaries

The local CLI emits JSON. Example commands use inclusive date arguments.

```sh
python -m attribution.cli revenue --start 2026-10-01 --end 2026-10-31
python -m attribution.cli usage --start 2026-10-01 --end 2026-10-31
python -m attribution.cli sync-ads --campaign "$CAMPAIGN_ID" --start 2026-10-01 --end 2026-10-31
```

- Revenue uses UTC purchase dates and latest verified status. Prices are gross milliunits scaled into separate currencies. Unknown amounts remain visible. Family Sharing does not create another sale. See `attribution/reporting.py` 6-67.
- Usage selects client calendar dates. Before 1.11.7 these were UTC. Current clients use US Central time. The CLI cohort starts at first usage and the dashboard funnel starts at registration. See `usage.py` 3-7 and 155-214, `dashboard_data.py` 70-78 and 420-475.
- Ad reports use UTC, up to 90 days per request range, pagination and atomic daily replacement. Campaign and keyword reports are different levels. Period revenue divided by period spend cannot establish acquisition-cohort performance. See `ads_reports.py` 20-91 and `cli.py` 12-43.

## Private dashboard

Revision `3fe8a7ca` serves the dashboard on loopback. The root loads the page. `/data?days=30` requests the summary, with zero for all dates and 3,650 as the upper limit. `dashboard.py:24–30` checks the caller and request host.

The optional local dashboard adds `DASHBOARD_LAN_NETWORK` and `DASHBOARD_LAN_HOSTS` in `dashboard.py:30–53`. Its reporting logic distinguishes linked accounts from unlinked registrations by build and incident category (`dashboard_data.py:84,121,294–319`, `dashboard/dashboard.js:554–561`, `dashboard/index.html:199`). The baseline reports device counts. The additional case at `tests/test_dashboard_data.py:7–22` raises the service inventory from 27 declarations and 31 inputs to 28 declarations and 32 inputs.

| Setting | Input |
|---|---|
| DASHBOARD_TIMEZONE | IANA zone, UTC default, for registration and purchase timestamps |
| DASHBOARD_USAGE_DAYS | utc by default or local for the configured activity zone. America/Chicago matches current clients. Historical UTC marks retain their original dates. |
| DASHBOARD_PROCEEDS_FILE | JSON rows containing date, territory, purchases, proceedsUSD and salesUSD, plus dayZone and through. Later amounts can be estimates. |
| DASHBOARD_STORE_FILE | JSON rows containing UTC date, metric, source, device and count. |
| DASHBOARD_WEEKLY_FILE | JSON with asOf, discoveryThrough, downloadsThrough, two reach and setup periods, pages and optional website breakdowns. |

Source is `attribution/dashboard.py` 21-68 and `dashboard_data.py` 3-20, 54-160. Website campaign and domain counts can overlap. Missing breakdowns are unknown. Dashboard dataAsOf follows the database file modification time. Independent report cutoffs still apply. Linked-account and unlinked-device breakdowns depend on the installed page and summary revision.

The player failure series counts distinct device-days independently of played days. The displayed ratio can exceed 100 percent or be undefined. A running proceeds total can contain estimates without an estimate label. A failed refresh can leave the previous series visible under another selected range. Source is `dashboard_data.py` 237-253 and `dashboard/dashboard.js` 323-356, 527-531 and 641-685.

## Recovery and verification

1. Confirm the expected environment and persistent database path before startup. An empty database can initialize successfully.
2. Preserve a consistent SQLite backup including committed WAL changes. A copy of the main file alone during active writes can omit transactions. Restore to isolated storage and validate schema, environment, latest dates, duplicate purchase handling and refund ordering before switching.
3. Check ingestion and private reporting independently. Compare representative totals in one currency, the activity calendar, independent report cutoffs and the rendered range. A successful health response alone does not establish ingestion.
4. After failed ad refresh, keep the previous complete report. Repeating the same completed range replaces snapshots. A failure classified as permanent in the app cannot be assumed to replay.
5. In a test environment, `python -m pip install -r requirements-dev.txt` followed by `python -m pytest tests` covers ingestion, verification rejection, report refresh and dashboard calculations. Core PurchaseOutboxTests and UsageLedgerTests cover client persistence and retry behavior. No automated deployment rollback or end-to-end store acceptance procedure is defined.
