[Documentation](REFERENCE.md) / Application architecture

# Optional services

## Optional application services

Select dependencies individually in the application's `terlan.toml`. The
[providers example](../examples/providers/terlan.toml) uses local checkout paths.
The framework and API starter require none of these packages. Each package
has its own reference under `packages/<name>/_build/docs/README.md` after
`make docs`. Run `make test-providers` for the
[executable examples](../examples/providers/scripts/CheckProviders.terls).

| Package | Contract and use |
| --- | --- |
| [turlo-cache](../packages/cache/src/turlo_cache/Cache.terl) | Use `Cache.open[T](capacity)` and keep the snapshot returned by each write. Supply `Monotonic` or a test clock. Expiry uses milliseconds and a full cache rejects new keys until a slot is freed. |
| [turlo-storage](../packages/storage/src/turlo_storage/Storage.terl) | Read and write bounded bytes with `ObjectKey`. Derive the scope from a trusted tenant and authorize each operation. Give `Disk` an existing private directory. Disk writes need application coordination and can leave partial files on failure. |
| [turlo-flags](../packages/flags/src/turlo_flags/Flags.terl) | Call `feature.enabled(subject, source)` with static settings or a subject-aware provider. A missing setting uses the declared fallback. An unavailable provider returns an error. |
| [turlo-mail](../packages/mail/src/turlo_mail/Mail.terl) | Send a plain text `Letter` or [add a Terlan HTML template](notifications.md#render-mail-with-terlan-html). The transport owns address validation, encoding and delivery. [Testing](../packages/mail/src/turlo_mail/Testing.terl) provides local capture and a simulated outage. Use a separate actor per test because captures in one actor share its mailbox. |
| [turlo-notifications](../packages/notifications/src/turlo_notifications/Notifications.terl) | Call `notice.dispatch(preferences, channel)` for immediate delivery or [queue multiple channels](notifications.md#queue-notifications) with independent retries. Pass a stable event ID. |

The [delivery example](../examples/providers/src/providers/Delivery.terl) connects
notifications and recovery to a local test mailbox. Applications choose the
production transport and can supply other channels independently. Vendor SDKs,
social login, Slack, SMS and search integrations stay outside the framework.

---

Previous · [Application design](architecture.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Running an API](deployment.md)
