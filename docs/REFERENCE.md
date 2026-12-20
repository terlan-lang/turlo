<a name="turlo-framework-reference"></a>

# Turlo documentation

Start with [installation](GETTING_STARTED.md), then explore the [product card](../examples/live/README.md) or the [tasks application](../examples/tasks). The [framework API](api.md) lists the modules in each namespace.

**Getting started**

[CLI and deployment](installation.md) · [Application structure](structure.md) · [Framework API](api.md) · [Inventory and task examples](examples.md)

**Application architecture**

[Application startup](bootstrap.md) · [Plugins](plugins.md) · [Application design](architecture.md) · [Optional services](services.md) · [Running an API](deployment.md)

**HTTP and security**

[Routing and signed URLs](routing.md) · [Middleware](middleware.md) · [Request contracts](requests.md) · [Validation and access control](validation.md) · [Responses and OpenAPI](responses.md) · [Request identity and channels](request-context.md) · [Browser authentication](authentication.md) · [Email verification and password reset](recovery.md)

**Views and live interfaces**

[Templates and assets](templates.md) · [AngularTS screens](angularts.md) · [Live events and endpoint functions](endpoints.md) · [Live records and lists](live.md)

**Database and models**

[Resource generation](resources.md) · [Schema migrations](migrations.md) · [PostgreSQL models](models.md) · [Model fields and codecs](fields.md) · [Database records and pagination](records.md) · [Typed SQL and schema verification](sql.md)

**Querying data**

[Scoped queries and filtering](queries.md) · [Ordering and search](ordering.md) · [Pagination and streaming](pagination.md) · [Collections and aggregates](collections.md) · [Calculated fields and SQL expressions](expressions.md) · [Subqueries and joins](joins.md)

**Relationships and writes**

[Defining relationships](relationships.md) · [Loading relationships](loading.md) · [Polymorphic and nested relationships](polymorphism.md) · [Inserts and upserts](writes.md) · [Updates and batch writes](updates.md) · [Model lifecycle](listeners.md) · [Transactions and events](transactions.md)

**Application services**

[Caching and feature flags](cache.md) · [File storage](storage.md) · [Mail and notifications](notifications.md) · [Processes, HTTP clients and streams](operations.md)

**Background work**

[Concurrency and supervision](concurrency.md) · [Queues and workers](queues.md) · [Task scheduling](scheduling.md) · [Durable workflows](workflows.md) · [Broadcasting](broadcasting.md)

**Testing and operations**

[Application testing](testing.md) · [Test fixtures](fixtures.md) · [Factories and seeding](factories.md) · [Request diagnostics](diagnostics.md) · [Task traces](traces.md) · [Creating a task](tasks.md)

---

## Getting started

### [CLI and deployment](installation.md)

- <a name="create-an-api-application"></a>[Create an API application](installation.md#create-an-api-application)
- <a name="compiled-commands"></a>[Compiled commands](installation.md#compiled-commands)
- <a name="legacy-shell-launcher"></a>[Legacy shell launcher](installation.md#legacy-shell-launcher)
- <a name="reproduce-a-build-from-a-clean-checkout"></a>[Reproduce a build from a clean checkout](installation.md#reproduce-a-build-from-a-clean-checkout)
- <a name="deploy-the-http-application-and-workers"></a>[Deploy the HTTP application and workers](installation.md#deploy-the-http-application-and-workers)
- <a name="upgrade-an-existing-generated-postgresql-app"></a>[Upgrade an existing generated PostgreSQL app](installation.md#upgrade-an-existing-generated-postgresql-app)

### [Application structure](structure.md)

- <a name="recommended-application-structure"></a>[Recommended application structure](structure.md#recommended-application-structure)

### [Framework API](api.md)

- <a name="framework-api-reference"></a>[Framework API reference](api.md#framework-api-reference)

### [Inventory and task examples](examples.md)

- <a name="rehearse-an-inventory-release"></a>[Rehearse an inventory release](examples.md#rehearse-an-inventory-release)
- <a name="run-the-example"></a>[Run the example](examples.md#run-the-example)

## Application architecture

### [Application startup](bootstrap.md)

- <a name="share-application-startup-across-http-and-commands"></a>[Share application startup across HTTP and commands](bootstrap.md#share-application-startup-across-http-and-commands)

### [Plugins](plugins.md)

- <a name="install-a-package-explicitly"></a>[Install a package explicitly](plugins.md#install-a-package-explicitly)
- <a name="register-channels-and-listeners"></a>[Register channels and listeners](plugins.md#register-channels-and-listeners)
- <a name="register-jobs-and-schedules"></a>[Register jobs and schedules](plugins.md#register-jobs-and-schedules)
- <a name="register-plugin-feature-flags"></a>[Register plugin feature flags](plugins.md#register-plugin-feature-flags)
- <a name="compose-failure-policies-and-logging"></a>[Compose failure policies and logging](plugins.md#compose-failure-policies-and-logging)
- <a name="select-plugin-drivers"></a>[Select plugin drivers](plugins.md#select-plugin-drivers)
- <a name="use-a-typed-plugin-service"></a>[Use a typed plugin service](plugins.md#use-a-typed-plugin-service)
- <a name="ship-package-views-and-assets"></a>[Ship package views and assets](plugins.md#ship-package-views-and-assets)
- <a name="install-plugin-middleware"></a>[Install plugin middleware](plugins.md#install-plugin-middleware)
- <a name="register-package-seeders"></a>[Register package seeders](plugins.md#register-package-seeders)
- <a name="register-plugin-lifecycle-hooks"></a>[Register plugin lifecycle hooks](plugins.md#register-plugin-lifecycle-hooks)

### [Application design](architecture.md)

- <a name="compose-application-settings-and-services"></a>[Compose application settings and services](architecture.md#compose-application-settings-and-services)

### [Optional services](services.md)

- <a name="optional-application-services"></a>[Optional application services](services.md#optional-application-services)

### [Running an API](deployment.md)

- <a name="run-and-deploy-an-api"></a>[Run and deploy an API](deployment.md#run-and-deploy-an-api)
- <a name="graceful-shutdown"></a>[Graceful shutdown](deployment.md#graceful-shutdown)
- <a name="inspect-http-pressure"></a>[Inspect HTTP pressure](deployment.md#inspect-http-pressure)

## HTTP and security

### [Routing and signed URLs](routing.md)

- <a name="list-mounted-routes"></a>[List mounted routes](routing.md#list-mounted-routes)
- <a name="register-a-resource"></a>[Register a resource](routing.md#register-a-resource)
- <a name="bind-a-resource-by-a-unique-field"></a>[Bind a resource by a unique field](routing.md#bind-a-resource-by-a-unique-field)
- <a name="write-through-a-generated-resource"></a>[Write through a generated resource](routing.md#write-through-a-generated-resource)
- <a name="record-an-event-before-commit"></a>[Record an event before commit](routing.md#record-an-event-before-commit)
- <a name="compose-individual-actions"></a>[Compose individual actions](routing.md#compose-individual-actions)
- <a name="compose-routes-and-generate-urls"></a>[Compose routes and generate URLs](routing.md#compose-routes-and-generate-urls)
- <a name="sign-named-links"></a>[Sign named links](routing.md#sign-named-links)

### [Middleware](middleware.md)

- <a name="compose-typed-middleware"></a>[Compose typed middleware](middleware.md#compose-typed-middleware)

### [Request contracts](requests.md)

- <a name="request-contract"></a>[Request contract](requests.md#request-contract)
- <a name="compose-typed-inputs"></a>[Compose typed inputs](requests.md#compose-typed-inputs)
- <a name="bind-path-query-and-form-fields"></a>[Bind path, query and form fields](requests.md#bind-path-query-and-form-fields)
- <a name="receive-multipart-files"></a>[Receive multipart files](requests.md#receive-multipart-files)
- <a name="validate-nested-json"></a>[Validate nested JSON](requests.md#validate-nested-json)
- <a name="validate-against-stored-values"></a>[Validate against stored values](requests.md#validate-against-stored-values)

### [Validation and access control](validation.md)

- <a name="prepare-a-draft-for-a-project"></a>[Prepare a draft for a project](validation.md#prepare-a-draft-for-a-project)
- <a name="reusable-validation-rules"></a>[Reusable validation rules](validation.md#reusable-validation-rules)
- <a name="protected-json-handlers"></a>[Protected JSON handlers](validation.md#protected-json-handlers)
- <a name="name-model-abilities"></a>[Name model abilities](validation.md#name-model-abilities)
- <a name="limit-task-previews"></a>[Limit task previews](validation.md#limit-task-previews)

### [Responses and OpenAPI](responses.md)

- <a name="export-openapi-with-the-turlo-cli"></a>[Export OpenAPI with the Turlo CLI](responses.md#export-openapi-with-the-turlo-cli)
- <a name="typed-responses"></a>[Typed responses](responses.md#typed-responses)
- <a name="negotiate-responses-and-report-failures"></a>[Negotiate responses and report failures](responses.md#negotiate-responses-and-report-failures)
- <a name="typed-json-endpoints"></a>[Typed JSON endpoints](responses.md#typed-json-endpoints)
- <a name="typed-tasks-client"></a>[Typed tasks client](responses.md#typed-tasks-client)
- <a name="public-task-preview"></a>[Public task preview](responses.md#public-task-preview)

### [Request identity and channels](request-context.md)

- <a name="read-request-identity"></a>[Read request identity](request-context.md#read-request-identity)
- <a name="resource-ownership-and-cleanup"></a>[Resource ownership and cleanup](request-context.md#resource-ownership-and-cleanup)
- <a name="channel-handlers"></a>[Channel handlers](request-context.md#channel-handlers)

### [Browser authentication](authentication.md)

- <a name="browser-authentication"></a>[Browser authentication](authentication.md#browser-authentication)
- <a name="browser-routes-and-flash-messages"></a>[Browser routes and flash messages](authentication.md#browser-routes-and-flash-messages)
- <a name="protect-application-cookies"></a>[Protect application cookies](authentication.md#protect-application-cookies)
- <a name="explicit-browser-session-management"></a>[Explicit browser session management](authentication.md#explicit-browser-session-management)

### [Email verification and password reset](recovery.md)

- <a name="email-verification-and-password-reset"></a>[Email verification and password reset](recovery.md#email-verification-and-password-reset)
- <a name="custom-account-providers"></a>[Custom account providers](recovery.md#custom-account-providers)

## Views and live interfaces

### [Templates and assets](templates.md)

- <a name="render-a-typed-terlan-html-view"></a>[Render a typed Terlan HTML view](templates.md#render-a-typed-terlan-html-view)
- <a name="choose-javascript-and-css-independently"></a>[Choose JavaScript and CSS independently](templates.md#choose-javascript-and-css-independently)

### [AngularTS screens](angularts.md)

- <a name="use-the-generated-angularts-screens"></a>[Use the generated AngularTS screens](angularts.md#use-the-generated-angularts-screens)

### [Live events and endpoint functions](endpoints.md)

- <a name="live-events"></a>[Live events](endpoints.md#live-events)
- <a name="endpoint-views"></a>[Endpoint views](endpoints.md#endpoint-views)

### [Live records and lists](live.md)

- <a name="live-records"></a>[Live records](live.md#live-records)
- <a name="live-lists"></a>[Live lists](live.md#live-lists)
- <a name="running-live-pages-on-multiple-replicas"></a>[Running live pages on multiple replicas](live.md#running-live-pages-on-multiple-replicas)
- <a name="filtered-live-queries"></a>[Filtered live queries](live.md#filtered-live-queries)
- <a name="reserve-the-last-unit"></a>[Reserve the last unit](live.md#reserve-the-last-unit)
- <a name="embedding-live-lists"></a>[Embedding live lists](live.md#embedding-live-lists)

## Database and models

### [Resource generation](resources.md)

- <a name="scaffold-a-postgresql-resource"></a>[Scaffold a PostgreSQL resource](resources.md#scaffold-a-postgresql-resource)

### [Schema migrations](migrations.md)

- <a name="generate-migrations-from-terlan"></a>[Generate migrations from Terlan](migrations.md#generate-migrations-from-terlan)
- <a name="clear-an-entire-table"></a>[Clear an entire table](migrations.md#clear-an-entire-table)
- <a name="inspect-a-schema-snapshot"></a>[Inspect a schema snapshot](migrations.md#inspect-a-schema-snapshot)
- <a name="squash-a-postgresql-schema"></a>[Squash a PostgreSQL schema](migrations.md#squash-a-postgresql-schema)
- <a name="run-migrations"></a>[Run migrations](migrations.md#run-migrations)
- <a name="database-deadlines"></a>[Database deadlines](migrations.md#database-deadlines)

### [PostgreSQL models](models.md)

- <a name="generate-a-scoped-postgresql-model"></a>[Generate a scoped PostgreSQL model](models.md#generate-a-scoped-postgresql-model)
- <a name="update-one-json-member"></a>[Update one JSON member](models.md#update-one-json-member)
- <a name="remove-a-json-member-or-replace-an-array-element"></a>[Remove a JSON member or replace an array element](models.md#remove-a-json-member-or-replace-an-array-element)
- <a name="compare-json-path-values"></a>[Compare JSON path values](models.md#compare-json-path-values)
- <a name="select-a-json-path"></a>[Select a JSON path](models.md#select-a-json-path)
- <a name="combine-json-filters"></a>[Combine JSON filters](models.md#combine-json-filters)

### [Model fields and codecs](fields.md)

- <a name="map-private-text-through-a-codec"></a>[Map private text through a codec](fields.md#map-private-text-through-a-codec)
- <a name="store-encrypted-columns"></a>[Store encrypted columns](fields.md#store-encrypted-columns)
- <a name="group-columns-into-an-embedded-value"></a>[Group columns into an embedded value](fields.md#group-columns-into-an-embedded-value)
- <a name="compare-timestamps-and-calendar-days"></a>[Compare timestamps and calendar days](fields.md#compare-timestamps-and-calendar-days)
- <a name="filter-by-local-calendar-parts-and-time-of-day"></a>[Filter by local calendar parts and time of day](fields.md#filter-by-local-calendar-parts-and-time-of-day)
- <a name="write-timestamp-fields"></a>[Write timestamp fields](fields.md#write-timestamp-fields)
- <a name="use-a-database-generated-key"></a>[Use a database-generated key](fields.md#use-a-database-generated-key)

### [Database records and pagination](records.md)

- <a name="how-turlo-maps-database-rows"></a>[How Turlo maps database rows](records.md#how-turlo-maps-database-rows)
- <a name="decode-pagination-before-querying"></a>[Decode pagination before querying](records.md#decode-pagination-before-querying)
- <a name="compose-a-scoped-query"></a>[Compose a scoped query](records.md#compose-a-scoped-query)
- <a name="resume-a-listing-by-task-id"></a>[Resume a listing by task ID](records.md#resume-a-listing-by-task-id)
- <a name="load-immutable-records-and-update-explicitly"></a>[Load immutable records and update explicitly](records.md#load-immutable-records-and-update-explicitly)
- <a name="load-related-data-explicitly"></a>[Load related data explicitly](records.md#load-related-data-explicitly)

### [Typed SQL and schema verification](sql.md)

- <a name="run-typed-sql-on-a-borrowed-connection"></a>[Run typed SQL on a borrowed connection](sql.md#run-typed-sql-on-a-borrowed-connection)
- <a name="write-a-custom-sql-report"></a>[Write a custom SQL report](sql.md#write-a-custom-sql-report)
- <a name="verify-the-postgresql-package"></a>[Verify the PostgreSQL package](sql.md#verify-the-postgresql-package)

## Querying data

### [Scoped queries and filtering](queries.md)

- <a name="reuse-a-scoped-query"></a>[Reuse a scoped query](queries.md#reuse-a-scoped-query)
- <a name="page-through-products-and-load-their-warehouses"></a>[Page through products and load their warehouses](queries.md#page-through-products-and-load-their-warehouses)
- <a name="resolve-a-filter-on-the-bound-session"></a>[Resolve a filter on the bound session](queries.md#resolve-a-filter-on-the-bound-session)
- <a name="compare-mapped-scalar-values"></a>[Compare mapped scalar values](queries.md#compare-mapped-scalar-values)

### [Ordering and search](ordering.md)

- <a name="replace-a-querys-ordering"></a>[Replace a query's ordering](ordering.md#replace-a-querys-ordering)
- <a name="shuffle-a-selection"></a>[Shuffle a selection](ordering.md#shuffle-a-selection)
- <a name="search-text-and-rank-matches"></a>[Search text and rank matches](ordering.md#search-text-and-rank-matches)
- <a name="find-similar-vectors"></a>[Find similar vectors](ordering.md#find-similar-vectors)
- <a name="rank-rows-by-priority"></a>[Rank rows by priority](ordering.md#rank-rows-by-priority)
- <a name="rank-by-a-related-count"></a>[Rank by a related count](ordering.md#rank-by-a-related-count)
- <a name="sort-by-a-grouped-scalar"></a>[Sort by a grouped scalar](ordering.md#sort-by-a-grouped-scalar)
- <a name="sort-by-a-field-from-one-related-row"></a>[Sort by a field from one related row](ordering.md#sort-by-a-field-from-one-related-row)

### [Pagination and streaming](pagination.md)

- <a name="read-an-arbitrary-window"></a>[Read an arbitrary window](pagination.md#read-an-arbitrary-window)
- <a name="limit-rows-per-group"></a>[Limit rows per group](pagination.md#limit-rows-per-group)
- <a name="page-children-for-several-parents"></a>[Page children for several parents](pagination.md#page-children-for-several-parents)
- <a name="process-ordered-batches"></a>[Process ordered batches](pagination.md#process-ordered-batches)
- <a name="select-fields-in-a-cursor-window"></a>[Select fields in a cursor window](pagination.md#select-fields-in-a-cursor-window)
- <a name="move-backward-through-a-query"></a>[Move backward through a query](pagination.md#move-backward-through-a-query)
- <a name="paginate-a-query-over-http"></a>[Paginate a query over HTTP](pagination.md#paginate-a-query-over-http)
- <a name="load-a-batch-for-a-page"></a>[Load a batch for a page](pagination.md#load-a-batch-for-a-page)
- <a name="authenticated-cursor-pages"></a>[Authenticated cursor pages](pagination.md#authenticated-cursor-pages)
- <a name="stream-a-selection"></a>[Stream a selection](pagination.md#stream-a-selection)

### [Collections and aggregates](collections.md)

- <a name="read-a-collection-and-inspect-its-sql"></a>[Read a collection and inspect its SQL](collections.md#read-a-collection-and-inspect-its-sql)
- <a name="order-the-combined-rows-of-a-union"></a>[Order the combined rows of a union](collections.md#order-the-combined-rows-of-a-union)
- <a name="read-the-first-match-or-require-exactly-one"></a>[Read the first match or require exactly one](collections.md#read-the-first-match-or-require-exactly-one)
- <a name="select-and-count-distinct-values"></a>[Select and count distinct values](collections.md#select-and-count-distinct-values)
- <a name="summarize-a-selection"></a>[Summarize a selection](collections.md#summarize-a-selection)
- <a name="preserve-exact-integer-totals-and-averages"></a>[Preserve exact integer totals and averages](collections.md#preserve-exact-integer-totals-and-averages)
- <a name="sum-decimal-and-floating-point-columns"></a>[Sum decimal and floating-point columns](collections.md#sum-decimal-and-floating-point-columns)
- <a name="page-through-numeric-values"></a>[Page through numeric values](collections.md#page-through-numeric-values)
- <a name="summarize-groups"></a>[Summarize groups](collections.md#summarize-groups)
- <a name="select-and-order-grouped-expressions"></a>[Select and order grouped expressions](collections.md#select-and-order-grouped-expressions)
- <a name="filter-groups-with-typed-conditions"></a>[Filter groups with typed conditions](collections.md#filter-groups-with-typed-conditions)

### [Calculated fields and SQL expressions](expressions.md)

- <a name="calculate-values-per-row"></a>[Calculate values per row](expressions.md#calculate-values-per-row)
- <a name="normalize-text-in-a-scoped-query"></a>[Normalize text in a scoped query](expressions.md#normalize-text-in-a-scoped-query)
- <a name="call-a-postgresql-text-function-in-a-scoped-query"></a>[Call a PostgreSQL text function in a scoped query](expressions.md#call-a-postgresql-text-function-in-a-scoped-query)
- <a name="call-a-postgresql-integer-function-in-a-scoped-query"></a>[Call a PostgreSQL integer function in a scoped query](expressions.md#call-a-postgresql-integer-function-in-a-scoped-query)
- <a name="mix-argument-and-result-types"></a>[Mix argument and result types](expressions.md#mix-argument-and-result-types)
- <a name="extend-a-scoped-query-with-postgresql-syntax"></a>[Extend a scoped query with PostgreSQL syntax](expressions.md#extend-a-scoped-query-with-postgresql-syntax)
- <a name="apply-a-postgresql-operator"></a>[Apply a PostgreSQL operator](expressions.md#apply-a-postgresql-operator)
- <a name="build-a-function-call-with-a-variable-number-of-arguments"></a>[Build a function call with a variable number of arguments](expressions.md#build-a-function-call-with-a-variable-number-of-arguments)
- <a name="split-stock-into-whole-cases-and-loose-units"></a>[Split stock into whole cases and loose units](expressions.md#split-stock-into-whole-cases-and-loose-units)
- <a name="select-calculations-without-mapped-columns"></a>[Select calculations without mapped columns](expressions.md#select-calculations-without-mapped-columns)
- <a name="select-several-calculations-per-row"></a>[Select several calculations per row](expressions.md#select-several-calculations-per-row)
- <a name="supply-a-fallback-for-sql-null"></a>[Supply a fallback for SQL NULL](expressions.md#supply-a-fallback-for-sql-null)
- <a name="choose-a-value-with-a-row-filter"></a>[Choose a value with a row filter](expressions.md#choose-a-value-with-a-row-filter)
- <a name="average-only-qualifying-values"></a>[Average only qualifying values](expressions.md#average-only-qualifying-values)
- <a name="guard-a-divisor"></a>[Guard a divisor](expressions.md#guard-a-divisor)
- <a name="group-calculated-values"></a>[Group calculated values](expressions.md#group-calculated-values)

### [Subqueries and joins](joins.md)

- <a name="compare-columns-and-subqueries"></a>[Compare columns and subqueries](joins.md#compare-columns-and-subqueries)
- <a name="select-one-scalar-value"></a>[Select one scalar value](joins.md#select-one-scalar-value)
- <a name="project-a-scalar-alongside-each-row"></a>[Project a scalar alongside each row](joins.md#project-a-scalar-alongside-each-row)
- <a name="combine-conditions-in-one-join"></a>[Combine conditions in one join](joins.md#combine-conditions-in-one-join)
- <a name="project-the-joined-rows"></a>[Project the joined rows](joins.md#project-the-joined-rows)
- <a name="join-a-grouped-query"></a>[Join a grouped query](joins.md#join-a-grouped-query)
- <a name="compare-a-record-with-its-group"></a>[Compare a record with its group](joins.md#compare-a-record-with-its-group)
- <a name="combine-conditions-on-a-grouped-join"></a>[Combine conditions on a grouped join](joins.md#combine-conditions-on-a-grouped-join)
- <a name="show-which-rows-match-a-filter"></a>[Show which rows match a filter](joins.md#show-which-rows-match-a-filter)

## Relationships and writes

### [Defining relationships](relationships.md)

- <a name="summarize-children-for-each-parent"></a>[Summarize children for each parent](relationships.md#summarize-children-for-each-parent)
- <a name="pick-one-child-per-parent"></a>[Pick one child per parent](relationships.md#pick-one-child-per-parent)
- <a name="select-children-through-another-model"></a>[Select children through another model](relationships.md#select-children-through-another-model)
- <a name="write-through-a-parent"></a>[Write through a parent](relationships.md#write-through-a-parent)
- <a name="one-to-one-relationships"></a>[One-to-one relationships](relationships.md#one-to-one-relationships)
- <a name="many-to-many-relationships"></a>[Many-to-many relationships](relationships.md#many-to-many-relationships)
- <a name="serialize-concurrent-link-changes"></a>[Serialize concurrent link changes](relationships.md#serialize-concurrent-link-changes)
- <a name="create-and-link-new-records"></a>[Create and link new records](relationships.md#create-and-link-new-records)

### [Loading relationships](loading.md)

- <a name="count-related-rows"></a>[Count related rows](loading.md#count-related-rows)
- <a name="load-only-missing-relationships"></a>[Load only missing relationships](loading.md#load-only-missing-relationships)
- <a name="serialize-loaded-relationships"></a>[Serialize loaded relationships](loading.md#serialize-loaded-relationships)
- <a name="serialize-a-nested-public-path"></a>[Serialize a nested public path](loading.md#serialize-a-nested-public-path)
- <a name="serialize-public-child-collections"></a>[Serialize public child collections](loading.md#serialize-public-child-collections)
- <a name="select-sibling-relationships"></a>[Select sibling relationships](loading.md#select-sibling-relationships)
- <a name="refresh-a-loaded-record"></a>[Refresh a loaded record](loading.md#refresh-a-loaded-record)
- <a name="filter-by-related-rows"></a>[Filter by related rows](loading.md#filter-by-related-rows)
- <a name="compare-several-fields-on-the-same-row"></a>[Compare several fields on the same row](loading.md#compare-several-fields-on-the-same-row)
- <a name="load-all-links-or-their-inverse"></a>[Load all links or their inverse](loading.md#load-all-links-or-their-inverse)

### [Polymorphic and nested relationships](polymorphism.md)

- <a name="polymorphic-subjects"></a>[Polymorphic subjects](polymorphism.md#polymorphic-subjects)
- <a name="look-up-and-filter-subjects"></a>[Look up and filter subjects](polymorphism.md#look-up-and-filter-subjects)
- <a name="summarize-children-across-subject-types"></a>[Summarize children across subject types](polymorphism.md#summarize-children-across-subject-types)
- <a name="serialize-a-loaded-subject"></a>[Serialize a loaded subject](polymorphism.md#serialize-a-loaded-subject)
- <a name="polymorphic-many-to-many-relationships"></a>[Polymorphic many-to-many relationships](polymorphism.md#polymorphic-many-to-many-relationships)
- <a name="create-records-through-a-polymorphic-join"></a>[Create records through a polymorphic join](polymorphism.md#create-records-through-a-polymorphic-join)
- <a name="start-a-path-from-the-inverse-side"></a>[Start a path from the inverse side](polymorphism.md#start-a-path-from-the-inverse-side)
- <a name="follow-one-subject-branch"></a>[Follow one subject branch](polymorphism.md#follow-one-subject-branch)
- <a name="forward-relationship-paths"></a>[Forward relationship paths](polymorphism.md#forward-relationship-paths)
- <a name="extend-a-loaded-relationship"></a>[Extend a loaded relationship](polymorphism.md#extend-a-loaded-relationship)
- <a name="extend-a-loaded-path"></a>[Extend a loaded path](polymorphism.md#extend-a-loaded-path)
- <a name="map-warehouse-relationships"></a>[Map warehouse relationships](polymorphism.md#map-warehouse-relationships)

### [Inserts and upserts](writes.md)

- <a name="compare-and-copy-records"></a>[Compare and copy records](writes.md#compare-and-copy-records)
- <a name="write-a-scoped-record"></a>[Write a scoped record](writes.md#write-a-scoped-record)
- <a name="insert-from-a-typed-query"></a>[Insert from a typed query](writes.md#insert-from-a-typed-query)
- <a name="insert-from-a-join"></a>[Insert from a join](writes.md#insert-from-a-join)
- <a name="insert-grouped-results"></a>[Insert grouped results](writes.md#insert-grouped-results)
- <a name="choose-which-fields-an-upsert-can-change"></a>[Choose which fields an upsert can change](writes.md#choose-which-fields-an-upsert-can-change)
- <a name="combine-incoming-and-stored-quantities"></a>[Combine incoming and stored quantities](writes.md#combine-incoming-and-stored-quantities)
- <a name="use-constants-and-other-columns-on-conflict"></a>[Use constants and other columns on conflict](writes.md#use-constants-and-other-columns-on-conflict)
- <a name="upsert-a-batch"></a>[Upsert a batch](writes.md#upsert-a-batch)
- <a name="match-a-different-unique-key"></a>[Match a different unique key](writes.md#match-a-different-unique-key)
- <a name="match-an-explicit-null"></a>[Match an explicit null](writes.md#match-an-explicit-null)
- <a name="skip-duplicate-inserts"></a>[Skip duplicate inserts](writes.md#skip-duplicate-inserts)

### [Updates and batch writes](updates.md)

- <a name="create-a-record-only-when-missing"></a>[Create a record only when missing](updates.md#create-a-record-only-when-missing)
- <a name="match-a-draft-by-selected-fields"></a>[Match a draft by selected fields](updates.md#match-a-draft-by-selected-fields)
- <a name="update-or-delete-a-selection"></a>[Update or delete a selection](updates.md#update-or-delete-a-selection)
- <a name="update-every-match-or-insert-one-draft"></a>[Update every match or insert one draft](updates.md#update-every-match-or-insert-one-draft)
- <a name="return-the-first-affected-row"></a>[Return the first affected row](updates.md#return-the-first-affected-row)
- <a name="return-selected-columns-from-a-write"></a>[Return selected columns from a write](updates.md#return-selected-columns-from-a-write)
- <a name="adjust-one-integer-atomically"></a>[Adjust one integer atomically](updates.md#adjust-one-integer-atomically)
- <a name="insert-a-batch-and-reload-snapshots"></a>[Insert a batch and reload snapshots](updates.md#insert-a-batch-and-reload-snapshots)
- <a name="prepare-new-records"></a>[Prepare new records](updates.md#prepare-new-records)
- <a name="use-a-model-in-a-request"></a>[Use a model in a request](updates.md#use-a-model-in-a-request)

### [Model lifecycle](listeners.md)

- <a name="observe-an-update-or-deletion"></a>[Observe an update or deletion](listeners.md#observe-an-update-or-deletion)
- <a name="skip-model-listeners-for-one-write"></a>[Skip model listeners for one write](listeners.md#skip-model-listeners-for-one-write)
- <a name="prepare-an-update-or-save-a-snapshot"></a>[Prepare an update or save a snapshot](listeners.md#prepare-an-update-or-save-a-snapshot)
- <a name="guard-a-single-deletion"></a>[Guard a single deletion](listeners.md#guard-a-single-deletion)
- <a name="delete-several-records-with-callbacks"></a>[Delete several records with callbacks](listeners.md#delete-several-records-with-callbacks)

### [Transactions and events](transactions.md)

- <a name="lock-rows-in-a-transaction"></a>[Lock rows in a transaction](transactions.md#lock-rows-in-a-transaction)
- <a name="deliver-a-result-after-commit"></a>[Deliver a result after commit](transactions.md#deliver-a-result-after-commit)
- <a name="retry-a-transaction-before-delivery"></a>[Retry a transaction before delivery](transactions.md#retry-a-transaction-before-delivery)
- <a name="dispatch-typed-events"></a>[Dispatch typed events](transactions.md#dispatch-typed-events)
- <a name="select-a-named-connection-and-observe-queries"></a>[Select a named connection and observe queries](transactions.md#select-a-named-connection-and-observe-queries)

## Application services

### [Caching and feature flags](cache.md)

- <a name="share-cache-entries-and-feature-decisions"></a>[Share cache entries and feature decisions](cache.md#share-cache-entries-and-feature-decisions)
- <a name="scope-feature-values"></a>[Scope feature values](cache.md#scope-feature-values)

### [File storage](storage.md)

- <a name="stream-files-on-named-disks"></a>[Stream files on named disks](storage.md#stream-files-on-named-disks)
- <a name="temporary-download-permissions"></a>[Temporary download permissions](storage.md#temporary-download-permissions)

### [Mail and notifications](notifications.md)

- <a name="render-mail-with-terlan-html"></a>[Render mail with Terlan HTML](notifications.md#render-mail-with-terlan-html)
- <a name="queue-notifications"></a>[Queue notifications](notifications.md#queue-notifications)

### [Processes, HTTP clients and streams](operations.md)

- <a name="run-a-bounded-command"></a>[Run a bounded command](operations.md#run-a-bounded-command)
- <a name="call-a-configured-http-service"></a>[Call a configured HTTP service](operations.md#call-a-configured-http-service)
- <a name="consume-live-output"></a>[Consume live output](operations.md#consume-live-output)

## Background work

### [Concurrency and supervision](concurrency.md)

- <a name="map-work-across-vm-actors"></a>[Map work across VM actors](concurrency.md#map-work-across-vm-actors)
- <a name="continue-work-after-a-response"></a>[Continue work after a response](concurrency.md#continue-work-after-a-response)
- <a name="supervised-workers-and-rooms"></a>[Supervised workers and rooms](concurrency.md#supervised-workers-and-rooms)

### [Queues and workers](queues.md)

- <a name="run-named-postgresql-queues"></a>[Run named PostgreSQL queues](queues.md#run-named-postgresql-queues)
- <a name="dispatch-a-batch-or-chain"></a>[Dispatch a batch or chain](queues.md#dispatch-a-batch-or-chain)
- <a name="wrap-a-handler-and-run-a-worker"></a>[Wrap a handler and run a worker](queues.md#wrap-a-handler-and-run-a-worker)
- <a name="consume-a-task-event"></a>[Consume a task event](queues.md#consume-a-task-event)
- <a name="test-retry-timing-and-schedules"></a>[Test retry timing and schedules](queues.md#test-retry-timing-and-schedules)
- <a name="run-the-task-worker"></a>[Run the task worker](queues.md#run-the-task-worker)

### [Task scheduling](scheduling.md)

- <a name="schedule-recurring-tasks"></a>[Schedule recurring tasks](scheduling.md#schedule-recurring-tasks)
- <a name="prevent-overlapping-schedule-runs"></a>[Prevent overlapping schedule runs](scheduling.md#prevent-overlapping-schedule-runs)

### [Durable workflows](workflows.md)

- <a name="run-a-durable-approval-workflow"></a>[Run a durable approval workflow](workflows.md#run-a-durable-approval-workflow)
- <a name="reuse-the-postgresql-workflow-journal"></a>[Reuse the PostgreSQL workflow journal](workflows.md#reuse-the-postgresql-workflow-journal)
- <a name="resolve-a-conflict-on-a-mapped-relation"></a>[Resolve a conflict on a mapped relation](workflows.md#resolve-a-conflict-on-a-mapped-relation)
- <a name="write-a-mapped-relation-with-a-compound-key"></a>[Write a mapped relation with a compound key](workflows.md#write-a-mapped-relation-with-a-compound-key)
- <a name="save-and-replay-named-steps"></a>[Save and replay named steps](workflows.md#save-and-replay-named-steps)
- <a name="persisting-transitions"></a>[Persisting transitions](workflows.md#persisting-transitions)
- <a name="deploying-new-versions"></a>[Deploying new versions](workflows.md#deploying-new-versions)

### [Broadcasting](broadcasting.md)

- <a name="broadcast-live-updates"></a>[Broadcast live updates](broadcasting.md#broadcast-live-updates)
- <a name="relay-committed-events-to-private-channels"></a>[Relay committed events to private channels](broadcasting.md#relay-committed-events-to-private-channels)

## Testing and operations

### [Application testing](testing.md)

- <a name="test-a-complete-application"></a>[Test a complete application](testing.md#test-a-complete-application)
- <a name="test-filters-and-handlers-without-a-server"></a>[Test filters and handlers without a server](testing.md#test-filters-and-handlers-without-a-server)

### [Test fixtures](fixtures.md)

- <a name="build-fixtures-and-seed-data"></a>[Build fixtures and seed data](fixtures.md#build-fixtures-and-seed-data)
- <a name="generate-repeatable-fixture-values"></a>[Generate repeatable fixture values](fixtures.md#generate-repeatable-fixture-values)
- <a name="combine-seeded-field-providers"></a>[Combine seeded field providers](fixtures.md#combine-seeded-field-providers)
- <a name="use-application-fixture-defaults"></a>[Use application fixture defaults](fixtures.md#use-application-fixture-defaults)
- <a name="continue-a-fixture-sequence-across-providers"></a>[Continue a fixture sequence across providers](fixtures.md#continue-a-fixture-sequence-across-providers)
- <a name="share-a-fixture-sequence-between-workers"></a>[Share a fixture sequence between workers](fixtures.md#share-a-fixture-sequence-between-workers)
- <a name="build-text-and-fixed-width-fixture-codes"></a>[Build text and fixed-width fixture codes](fixtures.md#build-text-and-fixed-width-fixture-codes)
- <a name="generate-fixture-identifiers-and-addresses"></a>[Generate fixture identifiers and addresses](fixtures.md#generate-fixture-identifiers-and-addresses)
- <a name="generate-exact-prices-and-floating-ratings"></a>[Generate exact prices and floating ratings](fixtures.md#generate-exact-prices-and-floating-ratings)
- <a name="share-a-clock-between-fixtures-and-queries"></a>[Share a clock between fixtures and queries](fixtures.md#share-a-clock-between-fixtures-and-queries)
- <a name="prepare-a-test-login"></a>[Prepare a test login](fixtures.md#prepare-a-test-login)

### [Factories and seeding](factories.md)

- <a name="insert-drafts-without-model-hooks"></a>[Insert drafts without model hooks](factories.md#insert-drafts-without-model-hooks)
- <a name="insert-factory-drafts-and-return-the-count"></a>[Insert factory drafts and return the count](factories.md#insert-factory-drafts-and-return-the-count)
- <a name="seed-related-records-in-one-transaction"></a>[Seed related records in one transaction](factories.md#seed-related-records-in-one-transaction)
- <a name="return-a-factory-graph-with-relationships-loaded"></a>[Return a factory graph with relationships loaded](factories.md#return-a-factory-graph-with-relationships-loaded)
- <a name="create-a-parent-for-each-child"></a>[Create a parent for each child](factories.md#create-a-parent-for-each-child)
- <a name="reuse-stored-parents"></a>[Reuse stored parents](factories.md#reuse-stored-parents)
- <a name="share-a-selected-parent-across-branches"></a>[Share a selected parent across branches](factories.md#share-a-selected-parent-across-branches)
- <a name="seed-children-across-subject-types"></a>[Seed children across subject types](factories.md#seed-children-across-subject-types)
- <a name="seed-many-to-many-links"></a>[Seed many-to-many links](factories.md#seed-many-to-many-links)
- <a name="supply-a-custom-factory-or-writer"></a>[Supply a custom factory or writer](factories.md#supply-a-custom-factory-or-writer)

### [Request diagnostics](diagnostics.md)

- <a name="inspect-a-request-and-its-jobs"></a>[Inspect a request and its jobs](diagnostics.md#inspect-a-request-and-its-jobs)

### [Task traces](traces.md)

- <a name="inspect-a-task-trace"></a>[Inspect a task trace](traces.md#inspect-a-task-trace)

### [Creating a task](tasks.md)

- <a name="create-a-task"></a>[Create a task](tasks.md#create-a-task)
