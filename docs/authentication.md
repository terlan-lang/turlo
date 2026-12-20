[Documentation](REFERENCE.md) / HTTP and security

# Browser authentication

Use [Identity](../src/turlo/auth/Identity.terl) for password login and typed
current-user access. Implement one `Users[Directory, User]` method,
`find_user(lookup)`. Match `ByLogin(login)`, `ById(id)` and
`ByToken(digest)` against eligible accounts in the current tenant.
Return `Ok(Some(account))` for a match, `Ok(None)` for a miss or disabled
account and `Err` for a provider failure. Use a stable nonempty subject ID,
the complete `std.crypto.Password.hash` value and a typed actor without
credentials in `Account[User]`. The [working example](../tests/identity/src/identity/Http.terl)
uses two accounts and swaps in disabled and unavailable providers.

For a credential check without a browser session, call
`guard.attempt({login: email, password: supplied}, db)`.
`Ok(identity)` carries the typed `identity.actor`. Handle `Err(Rejected)`
for invalid credentials and `Err(Unavailable)` when the check could not
run. Browser login calls this same method after checking the CSRF token.

```terlan
let guard = Guard(realm = "members");
Router()
    .get("/session", (request: Request) -> Browser.challenge(request))
    .post("/login", (request: Request) -> guard.login(request, db))
    .post("/logout", (request: Request) -> guard.logout(request))
    .get("/me", (request: Request) -> show(guard.user(request, db)))
    .get("/api", (request: Request) -> show(Identity.token_user(request, db))).
```

Here `show` takes `Result[User, Response]`. Project the user into the public
response on success and return the supplied response on failure. Invalid
credentials return 401, CSRF failures return 403 and provider errors return
503. Protect login with request size and rate limits. Use HTTPS and keep
passwords, hashes, cookies and tokens out of logs.

Fetch a session, then send JSON `login` and `password` fields with the
cookie and `X-CSRF-Token`. Save the replacement cookie and CSRF token
returned on login. Use both on logout. Choose a unique realm per tenant
and provider. `guard.user` reloads the user by ID and checks the realm and
password binding on every request. Changing the stored password hash
invalidates old sessions. The lower-level `Browser.identity` reads only
the stored subject and skips those checks.

`Identity.token_user` ignores cookies and passes only the SHA-256 digest
of the bearer token to the provider. Generate high-entropy tokens and
check expiry and revocation in the provider. The browser guard ignores
bearer credentials. Run `make test-identity test-identity-http` for
fresh-project and two-user HTTP tests.

### Browser routes and flash messages

Use a dedicated browser scope for routes that rely on session cookies.
The [session configuration](../src/turlo/auth/Browser.terl) supplies the router,
challenge and request checks. Share it with the identity guard.

```terlan
let web = Web();
let guard = Guard(realm = "members").using(web);
web.router()
    .get("/session", (request: Request) -> web.challenge(request))
    .post("/login", (request: Request) -> guard.login(request, db))
    .post("/logout", (request: Request) -> guard.logout(request))
    .post("/save", save).
```

The router checks every method except GET, HEAD and OPTIONS before
dispatch. Keep those three methods free of business mutations. Authenticate
and authorize protected actions separately. Keep bearer-only writes outside
this scope. Use `Browser.sessions(store)` to select a different
`SessionStore`. The provider supplies session lookup, data operations,
ID rotation, invalidation and cookie handling. See the
[isolated provider test](../tests/SessionStore.terls) for a test double.

Fetch the session before submitting a same-origin mutation. The challenge
and login responses set the readable `XSRF-TOKEN` cookie alongside the
HttpOnly session cookie. The server checks `X-XSRF-TOKEN` against the
session value. Other clients can send `X-CSRF-Token` using the JSON
`csrf` field. Send only one convention. Login rotates both values and
logout clears both cookies. Serve over HTTPS.

To carry a notice across a redirect, obtain `Ok(verified)` from
`web.verify(request)` and call `verified.flash("notice", "Saved")`.
Read it with `web.take_flash(request, "notice")` during the next admitted
request through `web.router()`. The following request discards any unread
messages. Apply the browser filter once per route. The default provider
uses separate read and write operations, so concurrent requests can race.
Use flash for UI messages.
Use an atomic store operation for any single-use authorization decision.

### Protect application cookies

Generate a separate 32-byte encryption key with
`Base64.encode_url_unpadded_bytes(Entropy.bytes(32))` once and keep it
in secret configuration. In the request handler, validate the current key
and any previous keys with `ProtectedCookies.keys(current, previous)`.
An invalid key returns `Err(InvalidCookieKey)`. With the returned keys,
`keys.write(response, "preference", "night", 300)` returns an updated
response or `Err(InvalidCookie)`. The cookie is Secure, HttpOnly,
SameSite=Lax and host-only. Use short names containing ASCII letters,
digits, hyphens or underscores. Keep the value small enough for the
encoded name and value to fit in 3950 bytes.

`keys.read(request, "preference")` returns `None` for missing, altered,
expired or renamed cookies. [ProtectedCookies](../src/turlo/auth/ProtectedCookies.terl)
uses Terlan's `std.crypto.Aead` with the cookie name in the authenticated
context and the deadline inside the encrypted payload. Deploy the updated
compiler and serving runtime together. New writes always use the current
key. Keep older keys available until their cookies expire, then remove them.
An intact cookie remains replayable until expiry or key removal. Keep
revocable login state in the session store.

Run `make test-cookies test-session-store test-identity-http` to check
key rotation, an alternate store and the [served application](../tests/identity/src/identity/Http.terl).

### Explicit browser session management

The [middleware example](../examples/middleware/src/middleware/BrowserRoutes.terl)
uses a separate browser login flow. Set `TURLO_BROWSER_TOKEN_SHA256` to the
lowercase SHA-256 digest of a high-entropy bearer credential before startup.
The demonstration maps one credential to the subject `editor`. Serve it over
HTTPS. The built-in session cookie is Secure, HttpOnly and SameSite=Lax.

1. Fetch `GET /browser/session`. Keep the cookie and the JSON `csrf` value.
2. Send both the bearer credential and `X-CSRF-Token` with that cookie to
   `POST /browser/login`. Replace the cookie and CSRF value with the ones
   returned on success. Login rotates the session identity.
3. Use the new cookie with `GET /browser/me`. Send the current token in
   `X-CSRF-Token` with `POST /browser/logout` to invalidate the session.

[Browser.verify](../src/turlo/auth/Browser.terl) rejects a missing, mismatched or
stale token before the handler changes session state. Call it explicitly on
every state-changing cookie-authenticated route. Only call `verified.login`
after authenticating the subject. `Session.existing` looks up a live cookie
without allocating a guest session. The token response uses `Cache-Control:
no-store`. Keep tokens out of URLs and logs. See the OWASP guidance on
[session rotation](https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html)
and [synchronizer tokens](https://cheatsheetseries.owasp.org/cheatsheets/Cross-Site_Request_Forgery_Prevention_Cheat_Sheet.html).

Run `make test-browser` for policy and live session checks. The loopback test
sends cookies explicitly and checks the response attributes. It does not
test browser enforcement of cookie rules or sharing sessions across servers.

---

Previous · [Request identity and channels](request-context.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Email verification and password reset](recovery.md)
