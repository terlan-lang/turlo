[Documentation](REFERENCE.md) / Database and models

# PostgreSQL models

## Generate a scoped PostgreSQL model

The [inventory app](../examples/inventory) uses the same product code in two
projects. Its [migration](../examples/inventory/db/migrations/20261213000000_inventory.sql)
declares a primary key of `(project, code)` on each table. After applying
migrations and running `turlo migrate snapshot`, declare each mapping
once in [db/models](../examples/inventory/db/models). Put referenced models first.

```text
inventory.Warehouse warehouses tenant depot label,created_at,updated_at --columns tenant=project,depot=code,label=display_name --write label --public depot,label,created_at,updated_at,revision --embed audit=created_at+updated_at
inventory.Product products project code warehouse,description,quantity,backup --columns description=product_description --write warehouse,description,quantity --belongs-to warehouse=Warehouse,backup=Warehouse --public code,description,quantity,revision --rules quantity=min:0 --embed details=description+quantity
inventory.Profile profiles tenant slug settings,notes,visibility --columns tenant=project,slug=code --write-selected --public slug,settings,notes,visibility,revision
inventory.Delivery deliveries tenant id sent_at,received_at --columns tenant=project,id=delivery_id,sent_at=dispatched_at --write-selected --public id,sent_at,received_at,revision --embed transit=sent_at+received_at
inventory.Reservation reservations project code product --write-selected --belongs-to product=Product
inventory.Specification specifications tenant id product,note --columns tenant=project,id=code,product=product_code --write product,note --belongs-to product=Product --public id,product
inventory.Stock stock_locations project id product,warehouse,bin,priority --columns product=product_code,warehouse=warehouse_code,bin=bin_label --write-selected --belongs-to product=Product,warehouse=Warehouse
inventory.Annotation annotations project code product,warehouse,message --columns product=product_code,warehouse=warehouse_code --write-selected --belongs-to product=Product,warehouse=Warehouse
inventory.Tag tags project code label --write-selected
inventory.Tagging taggings project id tag,item,location --columns tag=tag_code,item=product_code,location=warehouse_code --write-selected --belongs-to tag=Tag,item=Product,location=Warehouse
inventory.Vault vault_entries project code category,note,backup --columns note=private_note --write-selected --codec category=Classification,note=Encrypted,backup=Encrypted --public code,revision
```

Each line gives the module, table, scope, key and comma-separated fields to
read. Blank lines and lines beginning with `#` are ignored. By default the
mapper is read-only. Add `--write warehouse,quantity` to limit writable fields
or `--write-selected` to allow every selected field, including future additions
to that list. Keys and revision stay protected. The relationship option
derives a batch lookup from the scoped foreign key.

Use `--columns FIELD=COLUMN,...` for selected fields whose database names
differ. The warehouse field `label` maps to `display_name`. Refer to `label`
in the constructor, `--write`, `--public`, rules and relationships.
The generated SQL uses `display_name` for filters, reads, inserts and edits.
The scope and key can also use application names. Each physical column can
appear only once. The revision column keeps its name.

For example, the profile mapping exposes `{tenant, slug}` for PostgreSQL's
`(project, code)` key. Register the resource at `/projects/:tenant/profiles`.
Turlo derives the member parameter `:slug` and expects `slug` on POST.
Neither scope nor key can be changed through PATCH. The delivery mapping
exposes the generated `delivery_id` as `id`. PostgreSQL supplies it on insert.

```terlan
let places = Warehouse.bind(pool, editor.project);
places.query().filter(Warehouse.contains_label("North")).fetch(page)
```

PostgreSQL `json` and `jsonb` map to `Json`. Nullable columns use
`Option[Json]`. Pass documents directly, including arrays and scalar values.

```terlan
let profiles = Profile.bind(pool, editor.project);
let settings = Json.encode({enabled: true, tags: ["new"]});
profiles.create(NewProfile("basic", settings).with_notes(Some(Json.null())))
```

For nullable notes, `None` writes SQL NULL and `Some(Json.null())` stores a
JSON null. The distinction survives bulk inserts, reloads and equality filters.
Filters compare documents as JSONB, so object key order is irrelevant.
Both nulls appear as `null` in public JSON. On HTTP writes, `"notes": null`
clears the nullable column and `"settings": null` stores a JSON null in the
required column. Omitting a field on PATCH leaves it unchanged. See the
[profile checks](../examples/inventory/scripts/VerifyDocuments.terls).

Use the [generated document paths](../src/turlo/orm/Documents.terl) to select
object keys and array elements. Start at the document and add a `key` or
an `index` for each step. Keys and values are bound as data.

```terlan
let items = Profile.notes_path().key("items");
let first = items.index(0);
profiles.query().filter(first.key("price").exists().negate()).get()
```

This returns profiles without a price on the first item, including those
with SQL NULL notes. An explicit JSON null price counts as present.
`items.key("0")` selects an object member named `0`. `items.index(0)`
selects the first array element. An absent step, a different container
type or an out-of-range index leaves the path absent.

You can also pass a list of strings when the document determines how to
interpret each segment. For example, `Profile.notes_path(["items", "0"])`
can select either the first array element or an object member named `0`.

```terlan
let tags = Profile.settings_path(["tags"]);
profiles.query()
    .filter(tags.contains(Json.encode(["new"])))
    .filter(tags.has_length(1))
    .filter(Profile.notes_path(["review"]).is_missing())
    .fetch(page)
```

`equal_to(Json.null())` matches a stored JSON null. `exists()` includes it.
`is_missing()` matches a path that cannot be found in a stored document.
Both presence tests exclude SQL NULL columns. To match those, use
`Profile.field_notes().is_null()`. Containment uses PostgreSQL JSONB rules.

#### Update one JSON member

Each writable JSON or JSONB field gets a `put_<field>` query method. For
example, change the font size inside `settings.layout` on one profile.

```terlan
profiles.query()
    .filter(Profile.by_revision(revision))
    .put_settings("basic", "size", Json.int(16), parent = ["layout"])
```

Omit `parent` to edit the root object. Parent segments can traverse objects
and arrays. PostgreSQL binds the path, literal member name and value as
parameters. The write adds or replaces that member and keeps its siblings.
`Json.null()` stores a JSON null. Editing a `json` column uses JSONB semantics,
so formatting, key order and duplicate keys are not preserved.

The method returns `Ok(true)` and advances the revision once on a match,
even for an identical value. A scope, key or predicate mismatch returns
`Ok(false)`, as does a missing, null or non-object parent. Database errors
propagate. A borrowed transaction and query listeners apply as usual.
This operation skips record callbacks. Use `set_settings` on a change to
replace the entire document.

#### Remove a JSON member or replace an array element

Use the literal key to remove an object member. This also removes a key that
holds JSON null. A second removal returns `Ok(false)`.

```terlan
profiles.query().remove_settings_member("basic", "size", parent = ["layout"])
```

Use a zero-based integer to replace one existing array element.

```terlan
profiles.query().replace_settings_at("basic", 0, Json.string("sale"), parent = ["tags"])
```

Both operations accept an optional parent path. Omit it for a root object
or array. A missing path, wrong parent type, absent key or invalid index
returns `Ok(false)` without changing the revision. Negative indices never
count from the end. Replacement keeps the array length and order. The same
scope, predicate, transaction and revision rules apply as for `put_settings`.

Run `make test-documents-db` from Turlo to exercise the generated Profile
mapper on disposable PostgreSQL 18, including rollback, JSON and SQL nulls,
scope isolation and HTTP behavior. This requires Docker and `terlan-migrations`.

#### Compare JSON path values

Pass a scalar directly when comparing values. The following selection
requires a numeric price above 2 and a string label starting with `M`.

```terlan
let price = Profile.settings_path().key("items").index(0).key("price");
let label = Profile.settings_path(["label"]);
profiles.query([price.greater_than(2), label.like("M%")]).get()
```

`greater_than`, `at_least`, `less_than` and `at_most` compare values of
the same JSON kind. Integers and floats are both numbers. A string
such as `"20"` cannot pass a numeric threshold. `equal_to` and
`not_equal_to` also accept JSON documents and explicit JSON null.
A missing path matches neither equality nor inequality.
`like` and `not_like` test strings only. Pass `IgnoreCase` as the
second argument to use PostgreSQL's case-insensitive matching.

#### Select a JSON path

Reuse the same path in a filter, ordering or projection. The
[profile example](../examples/inventory/scripts/VerifyDocuments.terls) reads
the first item's price and the profile label without loading the entire
settings document.

Regenerate mappers with JSON columns to use these methods. Generated paths
now carry the filter, scope and model types. Array lengths use the same
integer expressions as other mapped calculations.

```terlan
let price = Profile.settings_path(["items"]).index(0).key("price");
let label = Profile.settings_path().key("label").text();
profiles.query().filter(price.greater_than(2))
    .order_by(label).select(Profile.column_slug(), label.and_select(price.value()))
```

`value()` preserves the JSON type. In a projection a stored JSON null
is `Some(Json.null())`. A missing path or SQL NULL returns `None`.
`text()` accepts JSON strings only. It removes the quotes and returns
`None` for other JSON kinds, so `label.uppercase()` runs only on text.
Use `SqlJsonb()` for a JSONB argument or result in a typed PostgreSQL
function or operator. For example, `UnaryFunction("jsonb_typeof", SqlJsonb(), SqlText())`
lets a query distinguish numbers from strings.

#### Combine JSON filters

`negate()` applies SQL `NOT` to the entire filter. For example,
`a.or_where(b).negate()` keeps rows where both conditions are false.
The authorized scope stays in effect. A comparison with an unknown result
stays unknown under negation, so use a presence test to include missing values.

To find profiles with at least two tags and no archived tag, reuse the
same typed path in both filters.

```terlan
profiles.query()
    .filter(tags.length().at_least(2))
    .filter(tags.does_not_contain(Json.encode(["archived"])))
    .fetch(page)
```

`does_not_contain` includes missing paths and SQL NULL. Add
`.filter(tags.exists())` when the path must be present. A stored JSON
null is a value and follows PostgreSQL containment rules.

`length()` accepts `equal_to`, `not_equal_to`, `less_than`, `at_most`,
`greater_than` and `at_least` with integer bounds. Every comparison
excludes missing paths, SQL NULL and non-arrays. `tags.has_length(0)`
and `tags.length().equal_to(0)` both match only empty arrays.
Use the same expression in a projection or ordering. For example,
`rows.order_by(tags.length()).select(Profile.column_slug(), tags.length())`
returns each slug with its optional array size.

Select an enum column like `visibility` to derive choices from the PostgreSQL
snapshot. The generator matches both schema and type name. Read values and
equality filters use the exact label string. For a typed insert or update,
use the generated field function to check a label before constructing the write.

```terlan
case Profile.visibility("team") {
    Some(team) -> profiles.create(NewProfile("shared", settings).with_visibility(team));
    None -> Err(Error(InvalidVisibility, "Unknown profile visibility"))
}
```

Here `InvalidVisibility` is an application error. Omitting `with_visibility`
uses the database default of `private`. A changed value goes through the
same check before `ProfileChange().set_visibility(team)`. HTTP writes
reject unknown labels with 422. Request and response schemas list the
choices in PostgreSQL order. Refresh the snapshot and regenerate affected
models after an enum migration.

Select a PostgreSQL `timestamptz` field to read it as a UTC string with
six fractional digits, such as `2026-12-13T10:15:00.123456Z`. Nullable
instants use `Option[String]`. Equality filters accept the same rendering.
Public timestamp properties carry the OpenAPI `date-time` format.

For a calendar day, parse a Terlan date with `Date.parse_iso` from
`std.time.Date`. Pass the resulting `Date` to a generated filter such as
`Delivery.sent_at_on(day, zone = "Europe/Riga")`. Omitting `zone` selects
UTC regardless of the database session. PostgreSQL converts each instant
to the requested local date, so the day may span 23 or 25 hours. SQL NULL
never matches. The date and zone are bound parameters. PostgreSQL reports
an unknown zone as a query error. See the [calendar checks](../examples/inventory/scripts/VerifyTimestamps.terls).

---

Previous · [Schema migrations](migrations.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Model fields and codecs](fields.md)
