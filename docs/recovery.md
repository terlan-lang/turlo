[Documentation](REFERENCE.md) / HTTP and security

# Email verification and password reset

In a generated PostgreSQL application, create the accounts and notification
tables with the [bundled migration script](../scripts/Accounts.terls). Review
the generated SQL before applying it.

```sh
turlo migrate generate accounts vendor/turlo/scripts/Accounts.terls
turlo migrate
```

Use the same [PostgreSQL provider](../src/turlo/auth/PostgresAccounts.terl) for
login, session lookup, verification and password reset. The application
chooses a realm, password policy, lifetime and rate limits. The
[example application](../tests/accounts/Http.terl) adds login and session
handlers to the same browser router.

```terlan
let web = Web();
let guard = Guard(realm = "members").using(web);
let storage = Session(environment.get("TERLAN_DATABASE_URL"));
when { Ok(accounts) <- Accounts(storage, Database.connect_default) }
else { _ -> Router() };
let flows = Flows(seconds = 600, accepts = (password: String) -> password.length() >= 16);
accounts.routes(guard, flows).mount(web.router()).
```

Import `turlo.auth.PostgresAccounts.Accounts`. The constructor defaults to
the public `accounts` table. Supply `table = "task_accounts"` for a different
mapping. An invalid identifier fails before the provider opens a connection.
Each worker claims only notifications for its configured account table.

Keep a URL-backed session in shared routes. Use `PooledSession(pool)` inside
a worker that owns its pool. The table name is a trusted lowercase
identifier in the public schema. Use the same canonical email spelling
at registration, login and reset. Store only a `Password.hash` result
in `password_hash`.

All four [routes](../src/turlo/auth/AccountFlows.terl) accept POST with the session
cookie and CSRF header. Supply request fields in a JSON object.

| Path | Route name | Fields | Result |
| --- | --- | --- | --- |
| `/forgot-password` | `password.email` | `email` | 202 for any accepted address, including an unknown one |
| `/reset-password` | `password.update` | `email`, `token`, `password` | 204 and invalidation of old sessions |
| `/email/verification-notification` | `verification.send` | None | 202 for the signed-in account |
| `/email/verify` | `verification.verify` | `token` | 204 for a matching signed-in account |

Verification always takes the address from the signed-in user. Invalid,
expired and consumed tokens share a 422 response. An unavailable provider
returns 503. Apply request limits and throttle by client and address.
The public reset request enqueues before any account lookup. This keeps
recipient eligibility and delivery failures out of the response path.
See the [OWASP password reset guidance](https://cheatsheetseries.owasp.org/cheatsheets/Forgot_Password_Cheat_Sheet.html).

In a background worker call `accounts.deliver_next(mail)` with a
`Recovery.Mailer`. The worker issues a token only for an eligible account
and delivers it to the registered address. Keep the token out of logs.
The queue stores addresses and purposes without raw tokens or passwords.
`Ok(false)` means no job is ready. `Ok(true)` includes suppressed mail for
unknown or already verified accounts. On failure, record the error
internally. Delivery must finish within the one-minute lease. A failed
attempt becomes eligible for retry after the lease expires, up to three
attempts. Inspect exhausted rows in `turlo_account_notifications`.
Workers skip locked rows in ID order and commit the lease before sending
mail. An acknowledgement for a replaced attempt returns `LostNotification` and
leaves the newer attempt intact.
Delivery may repeat after a crash. A newer challenge replaces the old one.

### Custom account providers

Use `flows.routes(store, queue, current)` to substitute an `AccountStore`,
`ChallengeQueue` and signed-in address resolver. In a custom worker, the
[Recovery](../src/turlo/auth/Recovery.terl) API also accepts an explicit mailer.

```terlan
let request = Recovery(email = address, seconds = 900);
request.send(PasswordReset, accounts, mail)
```

Only the mail adapter receives the raw token. Build links from a trusted origin.
Keep tokens out of logs. For public requests, return the same response for every
address and arrange asynchronous delivery to reduce timing differences. For
verification, take the address from the signed-in account and send
`EmailVerification` instead.

On redemption, call `request.verify(token, accounts)` for verification or
`request.reset(token, new_password, accounts)` after checking password policy.
Both return `Ok(true)` on success and `Ok(false)` when the challenge fails.
Handle `Err` internally. The deadline stored on issuance governs redemption.
Each reset uses `std.crypto.Password` to produce a salted Argon2id hash.

The PostgreSQL provider advances `session_epoch` on password replacement.
The migration's trigger also advances it when an email changes and clears
both pending challenges. The provider checks the epoch on each browser
lookup. Run `make test-recovery-db` for [concurrent redemption and revocation](../examples/tasks/scripts/VerifyRecovery.terls)
and `make test-accounts-db` for the [generated HTTP application](../tests/accounts/Check.terls).

---

Previous · [Browser authentication](authentication.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Templates and assets](templates.md)
