# Daybook API

Node 22+, Express and MongoDB. All paths below are relative to `/api/v1`, except `/health`. All personal endpoints require `Authorization: Bearer <accessToken>`; the server derives the user from that token. JSON requests and responses use UTF-8. Dates are `YYYY-MM-DD` in the user's timezone, times are `HH:mm`, timestamps are ISO 8601, IDs are UUIDs, and money is an integer in the currency's minor unit (for INR, paise). Do not send `userId`. Monetary values have a maximum of 1,000,000,000,000 minor units; amounts for expenses, income and savings entries must be positive. Passwords must be 10–72 characters and at most 72 UTF-8 bytes.

## Authentication and profile

| Method and path | Request or result |
| --- | --- |
| POST `/auth/register` | `{name,email,password}`; 201 returns `{user,accessToken,refreshToken}` |
| POST `/auth/login` | `{email,password}`; returns the same token envelope |
| POST `/auth/refresh` | `{refreshToken}`; rotates the refresh token and returns new tokens. Replay revokes sessions. |
| POST `/auth/logout` | `{refreshToken}`; 204 |
| POST `/auth/forgot-password` | `{email}`; same response whether or not the email is registered; requires configured SMTP for delivery |
| POST `/auth/reset-password` | `{token,password}`; invalidates sessions |
| GET/PATCH `/profile` | Read profile or update `{name}` |
| DELETE `/profile` | `{password}`; deletes the account and associated records; 204 |

## Records and synchronization

For `tasks`, `expenses`, `income`, `categories`, `budgets`, `savings-goals`, `savings-contributions` and `daily-reviews`, use GET `/<resource>` (paginated), GET `/<resource>/:id`, POST `/<resource>` (create), PATCH `/<resource>/:id` (edit), and DELETE `/<resource>/:id` (except daily reviews). GET `/notifications` and GET `/notifications/:id` are read-only; POST `/notifications/:id/read` and `/dismiss` apply actions. A pending missing-expense notification cannot be dismissed as resolved. List responses are `{items,total,page,limit}`. `page` defaults to 1, `limit` to 50 (maximum 200). Optional filters include `from`, `to`, `categoryId`, `taskId`, `search`, `minAmountMinor`, `maxAmountMinor`, and task `status`; applicability depends on the resource.

Each direct mutation requires a unique UUID `Idempotency-Key` header. Create accepts an optional client UUID `id` and defaults its base version to zero; update, delete and actions require `baseVersion` (or `version`) matching the last observed record. A retry with the same key and identical request returns `status: duplicate`; reusing the key with different content or editing a stale version returns 409. Never blindly replace a conflict. GET `/preferences` reads settings; PATCH `/preferences` uses the same header and version rules.

POST `/sync` accepts `{commands:[{id,type,recordId,baseVersion,payload}]}`. Each command ID is a UUID and is scoped to the user. Commands run sequentially, each in its own transaction, and return `{results:[{id,status,recordId,record?,code?,message?}]}`. Status is `applied`, `duplicate`, `conflict`, or `error`; HTTP 200 does not imply every command succeeded. Use a new command ID for any changed payload. Creates use `baseVersion: 0`; edits use the last server version. Fetch `/snapshot` and show conflicts for user review. Supported types are `task.upsert`, `task.delete`, `task.complete`, `expense.upsert`, `expense.delete`, `income.upsert`, `income.delete`, `category.upsert`, `category.delete`, `budget.upsert`, `budget.delete`, `goal.upsert`, `goal.delete`, `contribution.upsert`, `contribution.delete`, `notification.read`, `notification.dismiss`, `dailyReview.upsert`, and `preferences.update`.

Example (UUIDs must be replaced with unique client-generated UUIDs):

```json
{"commands":[{"id":"00000000-0000-4000-8000-000000000001","type":"task.upsert","recordId":"00000000-0000-4000-8000-000000000002","baseVersion":0,"payload":{"title":"Buy groceries","scheduledDate":"2026-11-30","involvesExpense":true,"plannedAmountMinor":50000}}]}
```

`POST /tasks/:id/complete` or `task.complete` accepts `{action:"expense"|"no_expense"|"later"|"reopen",expense?:{id,title,amountMinor,categoryId,expenseDate,expenseTime,notes,expenseClassification}}`. An `expense` action atomically creates the linked expense using its client-generated UUID. `later` preserves an unresolved expense; no amount is inferred. Multiple expenses may link to a spending task. Deleting a task unlinks its expenses rather than deleting them.

## Record payload fields

| Resource | Fields |
| --- | --- |
| task | `title`, `scheduledDate`, optional `description`, `scheduledTime`, `categoryId`, `priority` (`low`, `medium`, `high`), `involvesExpense`, `plannedAmountMinor`, `recurrence` (`none`, `daily`, `weekly`, `monthly`), `reminderTime` |
| expense | `title`, `amountMinor`, `expenseDate`, optional `taskId`, `categoryId`, `expenseTime`, `notes`, `expenseClassification` (`essential`, `non_essential`, `unclassified`), `clientRecordId` (must equal record ID) |
| income | `title`, `amountMinor`, `incomeDate`, optional `notes` |
| category | `name` |
| budget | `period` (`daily`, `weekly`, `monthly`, `category`), `amountMinor`, `startDate`, optional `categoryId`; category budgets require a category; weekly starts Monday, monthly and category start on day 1 |
| goal | `name`, `targetAmountMinor`, optional `targetDate` |
| contribution | `goalId`, `amountMinor`, `kind` (`contribution`, `withdrawal`), `contributionDate`, optional `notes`; withdrawals cannot exceed allocations on that date |
| dailyReview | `date`, `confirmed`, optional ISO timestamp `snoozedUntil`; pending expense confirmations must be resolved before confirming |
| preferences | `currency`, `timezone`, `openingBalanceMinor`, `expectedMonthlyIncomeMinor`, `monthlySavingsTargetMinor`, `reminderTime`, `notificationsEnabled`, `theme` (`system`, `light`, `dark`). Currency changes are locked after monetary records exist; values are not converted. |

GET `/snapshot` returns `{data,serverTime}` with all records and preferences. GET `/analytics?from=YYYY-MM-DD&to=YYYY-MM-DD` supplies calculated summaries and database totals. GET `/insights`, `/recommendations`, and `/plans?period=weekly|monthly` supply evidence-based results and estimates. GET `/export` returns personal JSON. POST `/maintenance` runs recurring-task and reminder maintenance, which also runs on snapshot requests and periodically while the server is running.

GET `/reports?format=csv|pdf&from=YYYY-MM-DD&to=YYYY-MM-DD&sections=income,categories` returns a downloadable financial report. `format` defaults to `csv`. Date bounds are inclusive; omitted dates default to the current month through today in the user's timezone. Select daily, weekly, or monthly expense reporting by setting the desired date bounds. `sections` is optional; omitting it includes all sections in CSV and the summary, categories, and budgets in PDF. If supplied, it must contain one or more distinct, comma-separated keys:

| Key | Contents |
| --- | --- |
| `summary` | Totals and counts, including unresolved expense confirmations |
| `expenses` | Recorded expense ledger |
| `income` | Recorded income |
| `categories` | Expense totals by category |
| `budgets` | Utilization for budgets overlapping the selected range; amounts cover each whole budget period |
| `planned` | Planned versus actual spending for confirmed tasks scheduled in the range; actuals include all transactions linked to each task |
| `tasks` | Recorded task-linked expense transactions dated in the range |
| `savings` | Recorded savings contributions and withdrawals |

Unknown, duplicate, or empty section keys return validation status 400. CSV amounts are integer minor units; counts are in the notes column without a currency. CSV text that could be interpreted as a spreadsheet formula is escaped. Report totals come from manually entered data, and savings movements are not expenses.

Errors have `{error:{code,message,details?}}`; validation is 400, missing authentication 401, cross-account records appear as 404, version conflicts 409, rate limits 429. Do not log tokens or passwords.

## Run and test

1. Copy `.env.example` to `.env`, generate a unique random `JWT_SECRET` of at least 32 characters, and adjust origins. For local development, `docker compose up --build` starts the API, a replica-set MongoDB and Mailpit at `http://localhost:8025`. API is at `http://localhost:4000/api/v1`; health is `/health`.
2. Alternatively run `npm ci` and `npm run dev` against a MongoDB replica set using `MONGODB_URI`. Transactions require a replica set or Atlas cluster, not a standalone MongoDB instance. For Compose's exposed MongoDB from the host, the sample direct connection URI avoids resolving the internal `mongo` hostname.
3. `npm test` runs calculation tests. To include HTTP checks, set `TEST_HTTP=1`. To run all integration tests, set `TEST_MONGODB_URI` to a **dedicated disposable replica-set database** and run `npm test`. The integration suite drops that database before and after testing. On PowerShell: `$env:TEST_MONGODB_URI='mongodb://127.0.0.1:27017/daybook_test?replicaSet=rs0&directConnection=true'; npm test`.
4. Production requires HTTPS in front of the API, a replica-set MongoDB, a strong secret, production HTTPS CORS origins and WEB_APP_URL, and SMTP configuration. Provision backups and restrict database/network access. Set `TRUST_PROXY=true` only behind a known proxy that overwrites forwarding headers. The included Compose setup is intended for local development and does not configure production database authentication or TLS.
