[Documentation](REFERENCE.md) / Database and models

# Model fields and codecs

## Map private text through a codec

The inventory vault maps three private text columns. Its mapping uses
`--codec category=Classification,note=Encrypted,backup=Encrypted`.
The field names are application names, so `note` still maps to the physical
column `private_note`. The SQL verifier checks the underlying text columns.

For a custom codec named `Classification`, supply an application module
with a public `ClassificationValue` type and two functions.

```terlan
pub encode(value: ClassificationValue): String ->
    case value { Internal -> "I"; Restricted -> "R" }.

pub decode(source: String): Result[ClassificationValue, Error] ->
    case source {
        "I" -> Ok(Internal);
        "R" -> Ok(Restricted);
        _ -> Err(Error(UnknownClassification, "Unknown classification"))
    }.
```

The [inventory codec](../examples/inventory/src/inventory/Classification.terl)
defines the value as an atom union. Generated constructors, changes and
projections use that type. SQL NULL stays outside the codec as `None`.
Use checked values at construction so encoding can always succeed.

## Store encrypted columns

`Encrypted` is a built-in codec. Generate separate field types by naming
each encrypted column in the mapping. Configure `ColumnKeys` once from
application secrets. Each key is 32 random bytes encoded as unpadded
base64url, as required by `std.crypto.Aead`. The constructor returns
`Err(InvalidColumnKey)` if any supplied key fails validation.

```terlan
import inventory.Vault.{NewVault, VaultNote, VaultBackup}.
import inventory.Classification.Internal.
import turlo.orm.ColumnKeys.ColumnKeys.

let draft = NewVault("a", Internal, VaultNote(keys, scope, note))
    .with_backup(Some(VaultBackup(keys, scope, backup)));
```

The constructors seal text before building SQL parameters. Insert with
`Vault.bind(pool, scope).create(draft)`. Use `record.value.open_note(keys)`
to request plaintext. The optional backup opens as `Ok(None)` for SQL NULL.
Reads load sealed values. A damaged envelope, a wrong key or a different
scope or column returns `Err(UnreadableColumn)` when opened.

The authenticated context contains the physical table, physical column
and scope. It omits the row key, so copying an envelope between rows of
the same scope and column is possible. When moving data to another scope,
open it in its original scope and seal it again with the destination scope.
For rotation, `ColumnKeys(current, [previous])` seals new values with the
current key and tries both on reads. Existing values retain their original
envelopes until explicitly rewritten.

Codec fields must be selected private text columns outside the key,
revision and relationship references. The generator omits scalar comparison
and ordering methods for these fields. Models with writable codec fields
require application HTTP write handlers. The generator rejects including
a codec field in `--public`. The
[PostgreSQL checks](../examples/inventory/scripts/VerifyCodecs.terls)
exercise both required and nullable fields, rotation, failed authentication
and the two-field public response.

## Group columns into an embedded value

Add `--embed details=description+quantity` to the product mapping in
`db/models`. Turlo generates the value, its constructor and the code that
binds both columns. No schema migration is needed.

```terlan
let details = ProductDetails(Some("blue mug"), 9);
let draft = details.draft("mug", "home");
let matching = products.query([Product.by_details(details)]);
let change = ProductChange().set_details(ProductDetails(None, 7));
```

`details.draft` accepts the remaining required fields in constructor order.
Use `draft.with_details(details)` on an existing draft. Later scalar setters
can override individual members. A grouped change writes all members with
one revision check. Passing `None` sets SQL NULL. Omit the assignment to
keep a database default on insertion.

`record.value.details()` reads the snapshot without a query.
`Product.by_details(details)` compares every member, including nulls.
It uses the mapped physical columns and the query's existing scope.
Groups containing vectors have no equality filter.

Use at least two distinct selected field names per group. Separate groups
with commas. Scope, key and revision are excluded. The generator emits
grouped writers only when every member is writable. A warehouse's
`--embed audit=created_at+updated_at` therefore supplies only a reader
and filter. The public HTTP projection stays unchanged.

For checked timestamps and enum labels, Turlo generates a separate input
type. With `--embed transit=sent_at+received_at`, use
`DeliveryTransitInput(start, Some(finish)).draft()` for checked timestamp
inputs. The snapshot returns `DeliveryTransit` with normalized UTC text.
See the [inventory checks](../examples/inventory/scripts/VerifyEmbedded.terls).

## Compare timestamps and calendar days

To find deliveries sent earlier today in Riga, capture the clock once.
Both predicates use the same instant even if the query runs after midnight.

```terlan
import inventory.Delivery.
import turlo.orm.Temporal.ReferenceTime.

let now = ReferenceTime();
let sent = Delivery.sent_at();
deliveries.query()
    .filter(sent.date("Europe/Riga").equal_to(now))
    .filter(sent.less_than(now))
    .fetch(page)
```

`ReferenceTime()` samples the system clock. Pass Unix nanoseconds to
`ReferenceTime(unix_ns)` to use an application clock or a fixed test
value. Turlo rounds down to the containing PostgreSQL microsecond.
Reusing a query preserves its reference time. Capture a fresh value
when the next execution should observe a later clock.

| Filter | Matches |
| --- | --- |
| `sent.greater_than(now)` | Future instants |
| `sent.at_most(now)` | The reference instant and earlier instants |
| `sent.date().less_than(now)` | Days before today in UTC |
| `sent.date("Europe/Riga").at_least(now)` | Today and later days in Riga |
| `sent.date().equal_to(day)` | The supplied Terlan `Date` in UTC |

Both views accept `equal_to`, `not_equal_to`, `less_than`, `at_most`,
`greater_than` and `at_least`. Supply a checked `Timestamp` from
`Timestamps.parse` or a `ReferenceTime` to either view. Only the calendar
view accepts a `Date`. For an instant reference, PostgreSQL converts both
sides to the chosen local day. A `Date` is already a calendar day. SQL
NULL is excluded from all six comparisons.

## Filter by local calendar parts and time of day

Use the same zone for the date and clock when applying a local cutoff.
This example finds deliveries sent before 09:30 on the first day of
each month in Riga.

```terlan
import inventory.Delivery.
import inventory.Delivery.{DeliveryMapper, DeliveryQuery}.
import std.core.Option.
import std.core.Option.{None, Some}.
import turlo.orm.Temporal.TimeOfDay.

early_deliveries(deliveries: DeliveryMapper): Option[DeliveryQuery] ->
    let sent = Delivery.sent_at();
    let zone = "Europe/Riga";
    when { Some(cutoff) <- TimeOfDay(9, 30) } else { _ -> None };
    Some(deliveries.query()
        .filter(sent.date(zone).day().equal_to(1))
        .filter(sent.time(zone).less_than(cutoff))).
```

Use `year()`, `month()` or `day()` on a date to compare its integer
components. Months start at 1. The day is the day of the month.
For example, `sent.date().month().equal_to(2)` matches every February
in UTC. Add a year filter to restrict the result to one February.

`TimeOfDay(hour, minute, second, microsecond)` returns an option.
Only the hour is required. Omitted components default to zero. The
constructor rejects values outside 0–23 hours, 0–59 minutes and seconds,
and 0–999999 microseconds.

Every view supports all six comparisons. A `ReferenceTime` or checked
`Timestamp` on the right uses the same zone and component as the column.
The [transition checks](../examples/inventory/scripts/VerifyTimestamps.terls)
show how a repeated local time matches two distinct instants and a skipped
hour matches none on the day of the change.

## Write timestamp fields

Leave `created_at` and `updated_at` out of `--write` and supply defaults
when they are required. A generated edit sets a selected
`updated_at` to `statement_timestamp()` unless PostgreSQL generates that
column. It leaves `created_at` unchanged. The [warehouse migration](../examples/inventory/db/migrations/20261213000003_inventory_columns.sql)
sets both defaults. See the [database checks](../examples/inventory/scripts/VerifyModels.terls)
for creation, optimistic updates and stale revisions.

Include other `timestamptz` fields in the write list to accept application
timestamps. Import `turlo.orm.Timestamps` and parse a value before a typed write.

```terlan
let deliveries = Delivery.bind(pool, editor.project);
case Timestamps.parse(input) {
    Some(sent) -> deliveries.create(NewDelivery(sent));
    None -> Err(Error(InvalidDispatchTime, "Expected an explicit time zone"))
}
```

The application chooses its error for invalid input. Generated HTTP writes
apply the same parser and return 422 on failure. Supply a valid calendar date,
`T`, hours, minutes, seconds, up to six fractional digits and either `Z` or
an offset from `-15:59` to `+15:59`. For example,
`2024-03-01T00:30:45.1+02:00` reads back as `2024-02-29T22:30:45.100000Z`.
Use `DeliveryChange().set_received_at(None)` to clear the nullable field.
See the [timestamp checks](../examples/inventory/scripts/VerifyTimestamps.terls).

`--public` selects the exact JSON fields and their order. The generator
derives `Product.public_json(record)` and `Product.public_schema()` together.
Both omit the project and warehouse in this example. The description stays
present even when it is null. The OpenAPI 3.1 schema permits a string or null.
Omitting `--public` generates neither method. Changes to the read or write
list never implicitly expose a new field. See [resource registration](routing.md#register-a-resource) for the generated GET actions.

`--rules` takes comma-separated rules for writable fields on a public
model. Use `quantity=min:0` for an inclusive integer minimum or
`title=nonblank` for a non-nullable string. The generator checks the
column type and rejects duplicate rules. Generated POST and PATCH handlers
validate supplied values before opening storage. The OpenAPI request
properties carry the same minimum or nonblank pattern. These HTTP rules
leave direct mapper writes and database defaults unchanged.

Run these commands from the application root. To work on one mapper, pass
its line as arguments after `generate` or `check`. The CLI processes mappings
in order and stops at the first failure. Earlier generated files remain.

```sh
turlo model generate
turlo model check
```

The checked-in example includes the generated model modules. Repeating generation
accepts identical files and refuses to replace changed source. Use `check`
in CI to compare the expected source with the existing module offline.
Review changes before moving an old file aside and generating a replacement.

```terlan
let products = Product.bind(pool, editor.project);
products.find("Sam's bolt")
```

Bind a scope from the authorized caller. The result is
`Result[Option[ProductRecord], Error]`. A matching snapshot exposes
`record.key`, `record.value` and `record.revision`. Missing or out-of-scope
rows yield `Ok(None)`. A database failure yields `Err`. Inside a transaction
pass its connection to `bind` and use the mapper only within that callback.
The [live test](../examples/inventory/scripts/VerifyModels.terls) shows both forms.

The [generator](../scripts/Model.terls) supports public PostgreSQL tables with
an ordered two-column primary key or a single identity primary key and
a separate non-null scope. Both shapes require an integer `revision`. It
selects the scope, key and revision automatically. Additional columns
can be text, varchar, integer, bigint, smallint, numeric, real, double precision,
boolean, timestamptz, json, jsonb or a PostgreSQL enum. Nullable fields
use `Option`. Use lowercase identifiers with letters, digits and underscores,
starting with a letter. Keep names within 56 bytes and avoid reserved words.
The pinned verifier checks the direct projection and the lookup including
any null markers before installation. The generated mapper binds values
through the caller's pool or connection.

## Use a database-generated key

The tasks table declares `id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY`.
Its [mapping](../examples/tasks/db/models) needs one line.

```text
tasks.TaskRow tasks project id title --write-selected --public id,project,title,revision --rules title=nonblank
```

Only the title belongs in the constructor. The bound mapper supplies the
authorized project. PostgreSQL supplies the ID and initial revision. The
[task creation path](../examples/tasks/src/tasks/Store.terl) uses that returned
ID to enqueue the creation event on the same connection.

```terlan
let tasks = TaskRow.bind(connection, project);
tasks.create(NewTaskRow(title))
```

---

Previous · [PostgreSQL models](models.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Database records and pagination](records.md)
