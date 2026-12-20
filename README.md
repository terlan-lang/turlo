<h1 align="center">Turlo</h1>

## About Turlo

Turlo is a full-stack web framework for [Terlan](https://github.com/terlan-lang/terlan). We believe developers should spend their time expressing business logic, while the framework takes care of the rest.

Turlo brings Terlan’s type system to every layer of your application, from database queries to interactive HTML templates. The same types you use to model your data can guide the compiler as it checks your queries, request handlers and views.

- [Routing](docs/routing.md) and composable [middleware](docs/middleware.md).
- [Typed request validation](docs/requests.md) and [response serialization](docs/responses.md#typed-responses).
- [Authentication](docs/authentication.md) and [authorization](docs/validation.md#protected-json-handlers).
- A [PostgreSQL ORM](docs/models.md) with typed queries and [relationships](docs/relationships.md).
- [Compile-time SQL verification](docs/sql.md#write-a-custom-sql-report) against your schema snapshot.
- [Schema migrations](docs/migrations.md) and [model generation](docs/models.md#generate-a-scoped-postgresql-model).
- [Generated resource APIs](docs/resources.md) with tests and [OpenAPI documentation](docs/responses.md).
- [Caching and feature flags](docs/cache.md).
- [Background jobs](docs/queues.md) and [task scheduling](docs/scheduling.md).
- [Concurrent tasks](docs/concurrency.md) and [durable workflows](docs/workflows.md).
- [Real-time event broadcasting](docs/broadcasting.md).
- [Reactive HTML templates](docs/templates.md) with [AngularTS](docs/angularts.md).
- [Endpoint Functions](docs/endpoints.md#endpoint-views), [Live Types](docs/live.md#live-records) and [Live Lists](docs/live.md#live-lists).
- An extensible [plugin system](docs/plugins.md).

With Turlo, you can build interactive, real-time applications entirely in Terlan, without writing JavaScript or maintaining a separate frontend API.

## Learning Turlo

If you’re new to Turlo, start with the [installation guide](docs/GETTING_STARTED.md) and get familiar with the [application structure](docs/structure.md). The [documentation](docs/REFERENCE.md) covers the framework in depth, with examples throughout.

## Contributing

We welcome [bug reports and feature ideas](https://github.com/terlan-lang/turlo/issues). A small example that shows what you're trying to build is a great way to start a discussion.

## Code of Conduct

Help us keep the Turlo community welcoming. Be patient with newcomers and respectful of different approaches to solving a problem.

## Security Vulnerabilities

Please report suspected vulnerabilities privately to the maintainers and keep sensitive details out of public issues.

## License

Turlo is open source and available under the [MIT license](LICENSE).
