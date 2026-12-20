[Documentation](REFERENCE.md) / Views and live interfaces

# Live events and endpoint functions

## Live events

Use a channel for an occurrence such as a successful reservation. Keep the
current quantity in the live record. A newly opened tab should see today's
stock without receiving a confirmation for an earlier action.

```terlan
pub struct ProductReserved { code: String, message: String }.

template ProductCard {
    product: Live[Product],
    reserved: Channel[ProductReserved],
} -> html {
    <article ng-app>
        <p>In stock: {product.quantity}</p>
        <button ng-post={reserve(product.code)}>Reserve one</button>
        <section ng-channel={reserved} aria-live="polite">
            <span ng-bind="message"></span>
        </section>
    </article>
}.
```

In the [view file](../tests/stock/views/ProductCard.terl), supply the live
record's authorized `load` function and `database(): Option[Pool]` for the
PostgreSQL journal. Install the broadcast tables once with
`turlo migrate generate broadcast vendor/turlo/scripts/Broadcast.terls`
and `turlo migrate`. Inside the [write transaction](../tests/stock/Stock.terl),
call the generated publisher and propagate its result.

```terlan
reserved(connection, code, ProductReserved(code = code, message = "Reserved one"))
```

The channel audience is everyone authorized to load that record. Use a record
key unique across that audience. Turlo journals only the text fields named by
the channel's child bindings, here `message`. It uses a separate event revision
and checks the session, expiry and record access on every read. Each page starts
at the committed journal head. Reconnects resume after the last delivery. If
the cursor falls outside the 128 retained events, the channel advances to the
current head without displaying older notices.

This version supports one channel on a live record view. Declare its event
struct locally. Each subscriber uses a `section` as shown, with one child
`span` bound to a string field. AngularTS distributes the event to all mounted
subscribers through `$eventBus`. They share one EventSource, separate from the
record stream. It reconnects after each finite SSE response, waiting 750 ms
when idle and 100 ms after a publication. Removing the last subscriber closes
that source. See [LiveEvents](../src/turlo/live/LiveEvents.terl).

## Endpoint views

Place one named view in `views/Name.terl`. Declare the record locally and
import public handlers with signature `(Request, String) -> Response`.
The [product card](../examples/live/README.md) uses a sibling HTML file.
The [ticket fixture](../tests/tickets/views/TicketCard.terl) shows the inline form.

```terlan
import tickets.Seats.claim.

pub struct Ticket { code: String, title: String }.

template TicketCard {
    ticket: Ticket,
} -> html {
    <article>
        <h1>{ticket.title}</h1>
        <button ng-post={claim(ticket.code)}>Claim a seat</button>
    </article>
}.
```

`turlo check`, `turlo build` and the development server generate modules in
`src/<namespace>/turlo_views/`. In the [ticket router](../tests/tickets/Tickets.terl),
`Endpoints.mount(router)` registers all views once. Call
`TicketCard.render(request, ticket)` to bind the page. The optional third argument
sets the lifetime in seconds, with a default of 300 and a maximum of 86400.

The generator accepts one named record prop and a simple string field path.
Use an entire unquoted `ng-get={handler(record.key)}` or
`ng-post={handler(record.key)}` attribute. The handler receives the current
request separately. Nested function calls and expressions outside the declared
prop are rejected. Terlan checks the generated calls and escapes the rendered
values. When an endpoint key has the wrong type, `turlo check` and `turlo build`
show its position in the inline view or external HTML
file, followed by the generated location. For example, the product card
must pass `reserve(product.code)`. Passing `product.quantity` supplies an
integer where the handler requires a string. A missing handler or one
with the wrong arity points to its name in the directive. A misspelled
text binding points to its field path. The generator also identifies
out-of-scope row actions, incorrect repeat sources and invalid channel
fields. The generated `.origins` files record these bindings alongside
the compiled views. When the compiler reports only a name shared by
several occurrences, Turlo shows the first matching binding. Errors
outside these bindings can still refer to the generated module.
Use Turlo to refresh the generated files
before calling `terlc` directly. Editing generated files stops
regeneration until the local edits are reconciled.

Keep reads side-effect free. Authorized writes must recheck access and update
state atomically. A valid link proves the original binding and browser session.
The [seat handler](../tests/tickets/Seats.terl) demonstrates a conditional write
using a test credential. The [PostgreSQL test](../tests/tickets/Check.terls)
revokes access after rendering and races two sessions for one seat.

---

Previous · [AngularTS screens](angularts.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Live records and lists](live.md)
