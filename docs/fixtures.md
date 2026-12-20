[Documentation](REFERENCE.md) / Testing and operations

# Test fixtures

## Build fixtures and seed data

For mapped models, pass a draft factory to the generated `seed_in` function.
The [inventory example](../examples/inventory/scripts/VerifyFactories.terls)
creates warehouses and assigns products to them in rotation.

```terlan
import turlo.orm.Factories.{Fake, Factory}.

stocked(draft: NewProduct): NewProduct -> draft.with_quantity(12).

let products = Factory((fake: Fake) ->
    NewProduct(fake.numbered("p"), fake.choose(first.key.depot, [second.key.depot])));
let shipment = products.after_making(stocked)
    .sequence((fake: Fake, draft: NewProduct, index: Int) ->
        draft.with_description(Some(fake.numbered("unit ") + "/" + index.to_string())));
Product.seed_in(storage, "factory", shipment, 3)
```

`first` and `second` are persisted warehouse records. This creates three
products in project `"factory"`. Supply a fifth argument to
start at another positive sequence. `drafts(count, start)` builds values
without storage. The mapper performs the entire nonempty insert in one
batch and returns records in input order.

Each draft passes through `state`, then `sequence`, then `after_making`.
Callbacks run in registration order within each stage. The original factory
stays unchanged. The batch index always starts at zero, so starting at 5
produces descriptions `unit 5/0`, `unit 6/1` and `unit 7/2`. Finalizers
run before the write and also run for in-memory drafts.

`Fake.numbered` appends the sequence number,
`Fake.email` produces addresses under `example.test`, and `Fake.choose`
cycles through a required first value and a list of alternatives.

## Generate repeatable fixture values

Use `Choices` for application values and `Numbers` for an inclusive range.
Both produce ordinary factories. Map the values to a generated draft type.

```terlan
import turlo.orm.Factories.{Choices, Numbers, Fake}.

let sites = Choices("east", "west", "east").unique()
    .map((fake: Fake, code: String) -> NewWarehouse(code, fake.numbered("Dock ")));
let products = Numbers(41, 43).unique().map((fake: Fake, sku: Int) ->
    NewProduct("sku" + sku.to_string(), fake.choose("east", ["west"])).with_quantity(sku));
```

`sites.drafts(2)` yields east and west in first-seen order. Use `cycle()`
to retain duplicates and repeat the sequence. `products.drafts(2)` yields
sku41 and sku42. Resume with `products.drafts(1, 3)` for sku43.
Repeating the same positions reproduces the same values. Uniqueness applies
to source positions within the series. A conversion can introduce duplicates,
and existing database values still need a unique constraint.

For a nonempty batch, reversed bounds return `Err(InvalidRange)` and exceeding
a unique series returns `Err(UniqueExhausted)` before any draft callback or
write. A mapped factory keeps those checks and runs the source states,
sequences and finalizers before conversion.

## Combine seeded field providers

Accept a `Factory[T]` for each field that a test or seeder needs to control.
The same product definition can use sampled warehouses for a load test
and one fixed warehouse for a regression test.

```terlan
inventory(depots: Factory[String], quantities: Factory[Int]): Factory[NewProduct] ->
    depots.combine(quantities, (fake: Fake, depot: String, quantity: Int) ->
        NewProduct(fake.numbered("unit"), depot).with_quantity(quantity)).

let sampled = inventory(Choices("east", "west").sample(45), Numbers(1, 30).sample(46));
let fixed = inventory(Choices("west").cycle(), Factory((fake: Fake) -> fake.sequence + 30));
```

`combine` checks both sources before generating rows. It passes completed
values from the same sequence position to the callback. Each source can
have its own states and finalizers. Use `map` for a single source.

```terlan
let featured = Numbers(1, 100).sample(7).map((fake: Fake, draw: Int) -> draw <= 25);
let addresses = Choices("owner", "agent").sample(9).map((fake: Fake, role: String) -> fake.email(role));
```

`sample` draws with replacement using `std.random.Random`. Repeated choices
have proportionally more weight. Integer bounds include both endpoints.
Seeds are nonnegative, including zero. A negative seed returns
`Err(InvalidSeed)` for a nonempty batch. Use distinct seeds for independent
fields. With the same runtime, seed and sequence position, each source
reproduces its draw even if you split a batch or interleave other requests.
Batch-local indices in a custom `sequence` callback still restart at zero.

## Use application fixture defaults

Every booted application can start a sequence with `app.fixtures()`.
It samples the clock once for that sequence. Hash a test password only
when you need one. No credential is generated at boot.

```terlan
let samples = app.fixtures(46);
let clock = samples.provider.clock;
let encoded = samples.provider.password(testPassword);
```

The default encoder is `std.crypto.Password.hash`. Reuse the encoded
value for a batch to avoid repeating the work. The seed controls sampled
data independently of password salts.

Set a fixed clock on a copy of the bootstrap for a test.

```terlan
import turlo.orm.FixtureDefaults.FixtureDefaults.
import turlo.orm.Temporal.ReferenceTime.

let timed = plan.fixture_defaults((_services) -> FixtureDefaults(ReferenceTime(0)));
```

The callback receives the current application's services each time
`app.fixtures()` starts a sequence. Pass `FixtureDefaults(clock, encode)`
to use a custom password encoder. See the [consuming application](../examples/providers/scripts/CheckExtensions.terls)
for a two-row example and [bootstrap checks](../tests/Bootstrap.terls) for
service overrides and application isolation.

## Continue a fixture sequence across providers

Use `Fixtures` to carry a typed provider and a seed through several batches.
Here the provider selects the warehouse. It can also be a record containing
an application clock, an encoded credential or field factories.

```terlan
import turlo.orm.Factories.{Factory, Fake, Fixtures, Numbers}.

stocked(depot: String, seed: Int): Factory[NewProduct] ->
    Numbers(1, 30).sample(seed).map((fake: Fake, quantity: Int) ->
        NewProduct(fake.numbered("unit"), depot).with_quantity(quantity)).

let samples = Fixtures("east", 46);
when {
    Ok(first) <- samples.take(stocked, 2);
    Ok(next) <- first.rest.with_provider("west").take(stocked)
} else { Err(reason) -> Err(reason) };
Ok(first.values.concat(next.values))
```

The [inventory test](../examples/inventory/scripts/VerifyBulkFactories.terls)
stores `unit1` and `unit2` in the east warehouse and `unit3` in the west.
The quantities match one three-row draw. The seed defaults to zero.

Pass `rest` forward to continue. Reusing `samples` replays the initial
positions, even in another actor. For concurrent consumers, use
[`parallel`](#share-a-fixture-sequence-between-workers). A failed or empty `take`
consumes no positions. A unique provider must keep the same value domain
and ordering across batches. Changing the alphabet or vocabulary can
repeat values. See the [clock and exhaustion checks](../tests/FixtureSeries.terls).

## Share a fixture sequence between workers

Use one `parallel` call when several workers need distinct positions in the
same sequence. Each worker can select its own provider. Here each depot
requests two keys from the same four-key alphabet.

```terlan
import turlo.orm.Factories.{Codes, Factory, Fake, Fixtures, SharedFixtures}.
import turlo.runtime.{Tasks, Work}.
import turlo.runtime.Work.Budget.

keys(depot: String, _seed: Int): Factory[String] ->
    Codes(1, "abcd").unique().map((fake: Fake, key: String) -> depot + "-" + key).

allocate(shared: SharedFixtures[String], depot: String, _budget: Budget): Result[List[String], Error] ->
    case shared.using(depot).draw(keys, 2) {
        Ok(values) -> Ok(values);
        Err(reason) -> Err(Error(reason, "Could not allocate depot keys"))
    }.

when {
    Ok(workers) <- Tasks.parallel(2);
    Ok(budget) <- Work.within_ms(5000);
    Ok(run) <- Fixtures("east").parallel(workers, ["east", "west"], budget, allocate)
} else { _ -> false };
run.values.length() == 2
```

The worker that draws first gets `a` and `b`. Results follow input order.
Continue from `run.rest` after completion. Invalid counts, empty requests
and exhausted domains consume no positions. Accepted batches reserve their
entire range before building rows. Only positions are coordinated. Keep the
same unique source and ordering in each worker. Sampling with replacement
can still produce duplicates.

Use `shared` only during its callback. Each worker owns its task mailbox
and opens its own database session. A failed task cancels its siblings.
Writes already committed by other workers remain committed. Replaying the
original sequence can repeat those keys. The [inventory example](../examples/inventory/scripts/VerifySharedFixtures.terls)
checks the keys and seeded quantities from both sessions.

## Build text and fixed-width fixture codes

Use the application's vocabulary to generate text that fits the screen.

```terlan
import turlo.orm.Factories.{Choices, Codes, Fake, Numbers}.

let words = Choices("blue", "clay", "mug", "white", "porcelain", "cup");
let labels = words.unique().join(3);
let products = Codes(4, "0123456789").unique().combine(labels,
    (fake: Fake, code: String, label: String) ->
        NewProduct(code, "shelf").with_description(Some(label)));
```

The first two products are `0000` with “blue clay mug” and `0001` with
“white porcelain cup”. Requesting three products returns
`Err(UniqueExhausted)` before the first write. To draw with replacement,
use `words.sample(21).join(3, "-")` for three-word slugs.

`join` groups consecutive samples. Its default separator is a space.
For variable lengths, `words.sample(21).join(Numbers(4, 10), 22)` reserves
ten positions per row and draws four to ten words. This keeps later rows
reproducible when resuming a batch. Finite sources must cover all reserved
positions. The inner batch index restarts at zero for each group. Apply a
formatting function with `state` and join again to build paragraphs.

`Codes(12).sample(4)` draws 12 ASCII letters or digits. A custom alphabet
can contain Unicode characters. Sampling preserves repeated characters as
weights. `unique()` deduplicates the alphabet and counts from zero in
alphabet order, keeping leading digits. Lengths and group sizes range
from 0 to 1000. An empty alphabet returns `Err(EmptyAlphabet)`.

Use `Choices(first).including(rest)` for a list loaded by the application.
Keep linked fields such as city, region and postal code in one record so
they are selected together. The [text fixture tests](../tests/FactoryText.terls)
show names, handles, addresses, example URLs and phone numbers. These
examples supply their own vocabulary and formatting rules. Check that
normalization preserves uniqueness when mapping a unique source.

## Generate fixture identifiers and addresses

Each method on `Identifiers` returns a `Factory[String]`. Select the format,
then use the same draft, transformation and persistence methods as any
other provider.

```terlan
import turlo.orm.Identifiers.Identifiers.
import turlo.orm.Temporal.ReferenceTime.

let ids = Identifiers(47);
let keys = ids.uuid();
let events = ids.ulid(ReferenceTime(1700000000123999999));
let clients = ids.ipv4();
let peers = ids.ipv6();
```

`uuid()` sets the version 4 and variant bits. `ulid(clock)` encodes the
clock's Unix millisecond in ten characters and draws a sixteen-character
suffix for each position. The example clock takes nanoseconds and yields
the prefix `01HF7YAT3V`. A pre-epoch clock returns `Err(InvalidRange)` on
a nonempty batch. A shared timestamp gives no ordering within a millisecond.

IPv4 uses host numbers 1–254 in the three TEST-NET blocks. IPv6 uses
`2001:db8::/32`. Use separate seeds for independent fields as in the
[inventory example](../examples/inventory/scripts/VerifyIdentifiers.terls).
These reproducible samples can repeat. Keep them confined to test data.

## Generate exact prices and floating ratings

`Decimals(1, 9, 2)` draws integer units from 100 through 900 inclusive.
Each `Decimal` carries `units` and `scale`, and `text()` preserves trailing
zeros. For example, `Decimal(1250, 2)` returns an exact value of 12.50
inside `Ok`. The constructor takes scaled units. The range takes whole bounds.

```terlan
import turlo.orm.Factories.{Decimal, Decimals, Fake, Floats}.

let costs = Decimals(1, 9, 2).sample(12);
let ratings = Floats(0.0, 5.0).sample(31);
let profiles = costs.combine(ratings, (fake: Fake, cost: Decimal, rating: Float) ->
    NewProfile(fake.numbered("offer"), Json.encode({price: cost.text(), rating: rating})));
```

This JSONB example stores the price as text to retain exact decimal places.
The rating is a JSON number in `[0.0, 5.0)`. Equal floating bounds give a
constant. Reversed ranges return `Err(InvalidRange)`. For nonempty decimal
batches a scale outside 0–18 returns `Err(InvalidScale)`, and a scaled
endpoint outside the signed integer range returns `Err(ScaleOverflow)`
before callbacks or SQL. Direct PostgreSQL numeric column mapping remains open.

## Share a clock between fixtures and queries

Pass one `ReferenceTime` to setup and assertions. `ReferenceTime()` captures
the system clock once. Use `ReferenceTime(nanos)` for a fixed Unix instant.

```terlan
import turlo.orm.Temporal.ReferenceTime.
import turlo.orm.Timestamps.Timestamp.

let clock = ReferenceTime(0);
let sent = clock.past(86400).sample(5)
    .map((fake: Fake, time: Timestamp) -> NewDelivery(time));
let earlier = Delivery.sent_at().less_than(clock);
```

The factory produces timestamps on 1969-12-31 UTC. Feed it to
`Delivery.seed_in(storage, "timed", sent, 3)` and count the rows with
`Delivery.bind(pool, "timed").query([earlier]).count()`.

`past(seconds)` and `future(seconds)` exclude the reference second for
positive spans. Zero selects that second. `clock.through(end)` includes both
endpoint seconds. `Times(first, last)` accepts Unix seconds directly.
Use `clock.past(86400).dates().sample(5)` to draw uniformly from the UTC
days touched by the interval, or `Dates(first, last).sample(5)` with two
`std.time.Date` values. A nonempty request returns `Err(InvalidRange)` for
invalid dates, reversed bounds, negative spans or years outside 1–9999.

## Prepare a test login

Use the application's password hashing function once per fixture setup.
The [identity test](../tests/Identity.terls) passes the encoded value into a
factory and verifies both accepted and rejected attempts through `Guard`.

```terlan
members(encoded: String, _seed: Int): Factory[Members] ->
    Factory((fake: Fake) -> Members(encoded = encoded, sequence = fake.sequence)).

let users = Fixtures(Password.hash(testPassword));
users.take(members, 2)
```

The test supplies its own password. The factory captures only the encoded
value. Replaying a data seed does not control password salts.

---

Previous · [Application testing](testing.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Factories and seeding](factories.md)
