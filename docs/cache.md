[Documentation](REFERENCE.md) / Application services

# Caching and feature flags

## Share cache entries and feature decisions

Generate the [PostgreSQL tables](../scripts/Cache.terls) once per database.

```sh
turlo migrate generate cache vendor/turlo/scripts/Cache.terls
turlo migrate
```

Select a [named store](../src/turlo/cache/PostgresCache.terl) using the current
actor's pool. Application code chooses the namespace, key, lifetime and
loader. Include the tenant and any permission-dependent fields in the key.

```terlan
import turlo.cache.PostgresCache.SharedCache.

when { Ok(cache) <- SharedCache(pool, "catalog") }
else { Err(reason) -> Err(reason) };
cache.remember("north/products/42", 60000, load_product).
```

The loader returns `Result[Json, Error]`. A hit skips the loader, including
when the cached value is JSON null. Concurrent misses serialize on the same
key. The winner holds a database connection while loading. Keep this work
short, avoid recursive loads of the same key and allow another connection
if the loader itself queries the database. A failed load rolls back its
claim. The next caller can try again.

| Operation | Result on success |
| --- | --- |
| `cache.get(key)` | `Some(value)` for live JSON or `None` on a miss |
| `cache.put(key, value, ttl_ms)` | Replaces the value and its deadline |
| `cache.forget(key)` | Whether a stored row was deleted |
| `cache.increment(key, delta, ttl_ms)` | New signed integer total. Only a missing or expired counter starts a new window |
| `cache.lock(name, ttl_ms)` | `Some(lease)` when acquired, `None` while another owner holds it |
| `lease.release()` | True only when this token still owns the unexpired lease |
| `cache.prune(limit)` | Total rows reclaimed, up to the limit each for expired values and expired locks |

PostgreSQL measures expiry using its own clock. Choose a positive lifetime
in milliseconds. Expiry permits another worker to acquire the lease while
the old worker may still be running. Use database constraints or version
checks for writes that must reject stale workers.

### Scope feature values

Implement `FeatureScope.feature_scope()` on the trusted application subject.
Return a stable nonblank identity containing its tenant, type and ID. Bind the
subject once with `cache.features(account)`. Check authorization separately.

```terlan
when { Ok(flags) <- cache.features(account) }
else { Err(reason) -> Err(reason) };
flags.active("new-checkout", () -> Ok(false)).
```

`active` requires a Boolean. Use `value(name, decide)` for JSON variants.
The first successful decision persists across processes and restarts.
`override_value(name, value)` takes precedence for this subject.
`clear_override(name)` restores the original assignment or allows a first
decision. `reset(name)` removes both. Feature assignments survive cache
pruning. Use the [two-process example](../tests/Cache.terls) to exercise these
contracts with `make test-cache-db`.

---

Previous · [Transactions and events](transactions.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [File storage](storage.md)
