[Documentation](REFERENCE.md) / Relationships and writes

# Model lifecycle

## Observe an update or deletion

Use `Warehouse.update_with(storage, key, revision, change, audit)` or
`Warehouse.delete_with(storage, key, revision, audit)` when a dependent
write must succeed in the same transaction. Implement the relevant trait
from `turlo.database.PostgresSessions` on the application listener.

| Trait | Callback receives |
| --- | --- |
| `Created[Audit, WarehouseRecord]` | `created(connection, saved)` receives the inserted record. |
| `Updated[Audit, WarehouseRecord]` | `updated(connection, previous, saved)` receives the locked original and the new snapshot from one statement. |
| `Deleted[Audit, WarehouseRecord]` | `deleted(connection, removed)` receives the removed record. |

Each callback returns `Result[Unit, Error]`. Use `TransactionSession(connection)`
for dependent model operations. A listener error rolls back an owned
transaction. In a borrowed transaction, propagate the error to the owner.
Missing records, stale revisions and rejected inputs skip the listener.

Inside an update listener, select a field from the two stored snapshots.
Import `turlo.orm.Records.Loaded` and the model type for the selector.

```terlan
saved.changed(previous, (place: Warehouse) -> place.label)
```

The result is `Some(change)` with typed `change.previous` and
`change.current` values, or `None` if the value is unchanged or the
scoped keys differ. A nullable field preserves both options, so clearing
the field yields a change whose current value is `None`. For document
content, select its serialized text explicitly.

To attach these callbacks to the generated HTTP resource, supply the
listeners in create, update and delete order. This example leaves creation
unchanged and uses the same audit policy for both member writes.

```terlan
Warehouse.crud_listening("projects.warehouses", "Warehouse", guard, storage,
    WarehouseNoEvent(), audit, audit)
```

The [inventory listener test](../examples/inventory/scripts/VerifyListeners.terls)
shows the transaction boundary. Keep irreversible side effects out of these
callbacks because COMMIT can still fail.

## Skip model listeners for one write

Use `without_listeners()` on a creation, update or deletion pipeline.
It returns a copy. The original keeps its registered listeners.

```terlan
let updates = ProductUpdate().prepare(rule).listen(audit);
updates.without_listeners().update_in(storage, product, ProductChange().add_quantity(3))
```

The copy still prepares the change and checks the record's scope and
revision. It skips the existing `Updated` listeners. A later `.listen(...)`
on the copy registers a new active listener.

| Pipeline | What the copy skips | What stays active |
| --- | --- | --- |
| `WarehouseCreation` | Existing `Created` listeners | Draft preparation, `after_creating` callbacks and dependent writes |
| `WarehouseUpdate` | Existing `Updated` listeners | Edit preparation and optimistic revision checks |
| `Deletion[WarehouseRecord]` | Existing `Deleted` listeners | Deletion guards on locked records |

Query listeners still observe SQL. For a conditional write, choose the
creation and update pipelines independently. For example,
`creation.without_listeners().update_prepared(storage, scope, draft, updates)`
skips creation listeners on an insert and keeps the supplied update
pipeline intact on a hit. See the [transaction tests](../examples/inventory/scripts/VerifyListenerControl.terls).

## Prepare an update or save a snapshot

Use the generated update pipeline for a change that depends on the current
record. Pass the loaded record to supply its scoped key and expected revision.

```terlan
let updates = ProductUpdate().prepare(rule).listen(audit);
updates.update_in(storage, product, ProductChange().add_quantity(3))
```

The rule implements `turlo.database.PostgresSessions.Updating`. Its
`updating(connection, previous, change)` method returns
`Result[ProductChange, Error]`. Each rule sees the same locked snapshot
and the edit returned by the previous rule.

| Pending operation | Read or change it |
| --- | --- |
| Set a quantity | `change.quantity()` returns the proposed absolute value or `None`. |
| Add a signed amount | `change.delta_quantity()` returns the adjustment or `None`. |
| Clear a nullable field | `change.description()` returns `Some(None)` for explicit SQL NULL. |
| Drop an assignment or adjustment | `change.without_quantity()` leaves the stored quantity untouched. |

An update skips unchanged assignments before preparation and again before
writing. An empty result keeps the revision and skips the update listener.
A signed adjustment is always evaluated by PostgreSQL.

The locking query compares `json` and `jsonb` as PostgreSQL `jsonb`. Object
key order and numeric formatting can differ. Array order matters, and SQL
NULL stays distinct from JSON null. The comparison requires documents
that PostgreSQL can cast to `jsonb`. Timestamps compare as instants at
microsecond precision, so changing only the UTC offset skips the edit.
If preparation supplies a new document or instant, Turlo rechecks it on
the locked row before writing. See the [comparison and query count tests](../examples/inventory/scripts/VerifyComparisons.terls).

Use `updates.save_in(storage, product, source.value)` to replace all writable
fields, including equal values. The destination keeps its identity and
scope. PostgreSQL manages timestamps and the revision. Use
`source.value.replacement()` to obtain the complete change for further edits.

For conditional writes, pass the update pipeline to the creation pipeline.

```terlan
let inserts = SpecificationCreation().prepare(defaults);
let updates = SpecificationUpdate().prepare(rule);
inserts.update_prepared(storage, project, draft, updates, SpecificationByProduct)
```

Only a changed match runs the update rules. Assigning the selected product
inside a rule fails with `SpecificationProtectedEdit`. Missing and stale
revisions skip update callbacks. A rejection or a conflict following a
callback rolls back its database writes on the supplied connection. See
[the PostgreSQL checks](../examples/inventory/scripts/VerifyUpdates.terls).

## Guard a single deletion

Use `Warehouse.delete_guarded(storage, record.key, record.revision, hooks)`
with the same `Deletion[WarehouseRecord]` as a batch. Guards see the locked
snapshot. The call returns the deleted record on success. Missing rows and
stale revisions skip both phases. A guard or listener failure rolls back
the deletion and dependent database work.

## Delete several records with callbacks

Pass local keys and one authorized scope. The mapper skips missing keys
and visits each matched record once in ascending key order.

```terlan
import inventory.Warehouse.WarehouseRecord.
import turlo.orm.Deletion.Deletion.

let hooks = Deletion[WarehouseRecord]().guard(policy).listen(audit);
Warehouse.destroy_with(storage, project, ["west", "main", "west"], hooks)
```

Implement `turlo.orm.Deletion.Deleting` on the policy and
`turlo.database.PostgresSessions.Deleted` on the listener. Both methods
receive the transaction connection and a record and return
`Result[Unit, Error]`. The mapper locks the matching rows, runs all
`deleting` guards, deletes the locked revisions in one statement, then
calls `deleted` for every removed row. Multiple guards or listeners run
in registration order for each record.

An empty input skips storage. With no matches only the locking query runs.
A successful nonempty batch takes two statements plus callback work and
transaction control. If a guard changes a revision or a trigger suppresses
a deletion, the mapper returns an error with code `IncompleteDeletion`.
Any failure rolls back the batch and its transactional callback writes.
An existing transaction retains work done before this call.

Use `Warehouse.destroy_in(storage, project, keys)` for the same key and
revision checks without callbacks. Use `query.delete_all()` for a direct
predicate-based deletion.

---

Previous · [Updates and batch writes](updates.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Transactions and events](transactions.md)
