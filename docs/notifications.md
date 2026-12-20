[Documentation](REFERENCE.md) / Application services

# Mail and notifications

## Render mail with Terlan HTML

Keep [welcome.terl.html](../examples/providers/src/providers/welcome.terl.html)
beside the module that declares the template. Terlan escapes the recipient's
name when rendering the HTML. The plain text alternative keeps the original name.

```html
<main><h1>Welcome</h1><p>Hello, {name}!</p></main>
```

```terlan
template Welcome from "./welcome.terl.html" {
    name: String,
}.

welcome_html(name: String): Template.Html -> Welcome(name = name).

pub welcome(address: String, name: String): Multipart ->
    Letter(recipient = address, subject = "Welcome", body = "Hello, " + name + "!").html(welcome_html(name)).
```

Call `welcome(address, name).attach("receipt.pdf", bytes).send(transport)`
with a `MultipartTransport`. Each attachment holds its bytes in memory.
The transport encodes the alternatives and attachments for its provider.
Use `MultipartInbox()` and `Testing.next_multipart()` to inspect
the accepted message locally. The [provider check](../examples/providers/scripts/CheckProviders.terls)
compares the text and HTML renderings and checks attachment order.

## Queue notifications

Generated apps can enable the optional package under `[dependencies]` in
`terlan.toml`. For mail rendering add `turlo-mail` from the same snapshot.

```toml
turlo-notifications = { path = "vendor/turlo/packages/notifications" }
turlo-mail = { path = "vendor/turlo/packages/mail" }
```

Generate the jobs migration once per application. Skip the first command
when the queue tables already exist.

```sh
turlo migrate generate jobs vendor/turlo/scripts/Jobs.terls
turlo migrate generate notifications vendor/turlo/scripts/Notifications.terls
turlo migrate
```

Use a dedicated queue from `PostgresJobs.named(pool, "alerts")`. Call
`notice.queue(jobs, ["mail", "inbox"])` to enqueue both channels in one
transaction. Use the returned batch ID with `jobs.progress(id)` or
`jobs.cancel_group(id)`. Each channel has its own job and retry count.
Pass a third argument such as `notice.queue(jobs, ["mail"], 30000)` to defer
delivery by 30 seconds. A negative delay rejects the entire batch.
The queue stores the notice text until processing succeeds. Avoid secrets
and restrict access to pending and quarantined jobs.

Implement [Channels](../packages/notifications/src/turlo_notifications/Delivery.terl)
on your application provider. In `allows` read current preferences for the
recipient, topic and channel. Return an error for a failed lookup. In
`deliver` use the supplied connection for local writes and pass
`item.key` as the idempotency key for external calls. Enforce the remaining
worker budget. Bind the provider with
`jobs.consumer(Delivery.handler(provider), policy)` and run the usual queue worker.

Receipts identify a recipient, topic, event ID and channel across the whole
database. Include tenant identity in your identifiers when sharing a database.
Reuse the same event ID on retries and choose a new ID for an intentional resend.
Acceptance and opt-out are terminal for that key while the receipt exists.
A failure rolls back the receipt so a retry checks preferences again.
An external provider can accept a request before a worker loses its reply.
Only a provider that honors the key can prevent duplicates in that window.
An opt-out stops future attempts and cannot recall an earlier submission.

Run `make test-notifications-db` for a [generated application test](../tests/Notifications.terls)
with a local inbox and an independent simulated mail provider.

---

Previous · [File storage](storage.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Processes, HTTP clients and streams](operations.md)
