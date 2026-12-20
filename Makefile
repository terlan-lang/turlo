TERLC ?= terlc
COMPILER := $(if $(findstring /,$(TERLC)),$(abspath $(TERLC)),$(TERLC))
# Built HTTP servers may start a compiler helper from the application directory.
export TERLAN_COMPILER := $(shell command -v "$(COMPILER)")
TASKS := examples/tasks
.DEFAULT_GOAL := check

.PHONY: migration-tool
migration-tool:
	@command -v "$${TERLAN_MIGRATIONS:-terlan-migrations}" >/dev/null

.PHONY: tasks-packages check build test test-db test-http test-http-unconfigured test-openapi test-routes test-migrations test-new test-postgres-verifier migrate serve work-once

.PHONY: inventory-packages docs-inventory test-models test-models-db test-schema test-schema-db test-schema-baseline-db test-events-db
test-schema:
	"$(COMPILER)" run tests/SchemaBuilder.terls --out-dir _build/schema-builder

test-extensions-db test-schema-db test-schema-baseline-db: inventory-packages
tasks-packages: app := $(TASKS)
inventory-packages: app := examples/inventory
tasks-packages inventory-packages:
	@rev=$$(sed -n 's/^rev = "\([0-9a-f]*\)"$$/\1/p' $(app)/terlan.lock); \
		bin/seed-package distribution/terlan-postgres.bundle https://github.com/terlan-lang/terlan-postgres.git "$$rev" "$${TERLAN_PACKAGE_CACHE_DIR:-$(app)/.terlan/packages}"
	"$(COMPILER)" package fetch $(app)

docs-inventory: inventory-packages
	cd examples/inventory && "$(COMPILER)" doc src --format markdown --out-dir _build/docs
	cd examples/inventory && "$(COMPILER)" doc src --format json --out-dir _build/docs
	cd examples/inventory && "$(COMPILER)" run ../../scripts/CheckDocs.terls --out-dir _build/check-docs

test-models: docs-inventory tasks-packages
	"$(COMPILER)" run tests/InsertPlans.terls --out-dir _build/insert-plans
	cd examples/inventory && "$(COMPILER)" run scripts/CheckWrites.terls --out-dir _build/check-writes
	cd $(TASKS) && TERLC="$(COMPILER)" ../../bin/turlo model check
	TERLC="$(COMPILER)" "$(COMPILER)" run tests/Models.terls

.PHONY: test-inventory-http test-inventory-deadline test-postgres-db test-documents-db test-unions-db test-calculations-db test-sql-sessions-db
INVENTORY_DB_TESTS := test-events-db test-validation-db test-models-db test-postgres-db test-documents-db test-unions-db test-calculations-db test-sql-sessions-db test-inventory-deadline test-inventory-http
.PHONY: test-vectors-db
POSTGRES_IMAGE := postgres:18-alpine
test-vectors-db: POSTGRES_IMAGE := pgvector/pgvector:pg18
test-vectors-db: inventory-packages
$(INVENTORY_DB_TESTS): PG_STATS = -c shared_preload_libraries=pg_stat_statements
test-postgres-consumer-db: PG_STATS = -c shared_preload_libraries=pg_stat_statements
test-models-db test-postgres-db test-postgres-consumer-db: PG_STATS += -c timezone=Europe/Riga
$(INVENTORY_DB_TESTS): inventory-packages

OPTIONAL_PACKAGES := $(patsubst packages/%/terlan.toml,%,$(wildcard packages/*/terlan.toml))
.PHONY: docs docs-packages test-providers
docs-packages:
	@set -eu; for part in $(OPTIONAL_PACKAGES); do ( \
		cd packages/$$part; \
		"$(COMPILER)" doc src --format markdown --out-dir _build/docs; \
		"$(COMPILER)" doc src --format json --out-dir _build/docs; \
		"$(COMPILER)" run ../../scripts/CheckDocs.terls; \
	); done

test-providers:
	cd examples/providers && "$(COMPILER)" run scripts/CheckProviders.terls

.PHONY: test-processes
test-processes:
	"$(COMPILER)" run tests/CheckProcesses.terls --out-dir _build/check-processes

.PHONY: test-files test-files-new
test-files:
	cd examples/providers && "$(COMPILER)" run scripts/CheckFiles.terls

test-files-new:
	@set -eu; \
	root=$$(mktemp -d); trap 'rm -r -- "$$root"' EXIT; \
	export TERLC="$(COMPILER)"; bin/turlo new "$$root/orders" --database postgres; \
	cp examples/providers/scripts/CheckFiles.terls "$$root/orders/scripts/"; \
	cd "$$root/orders"; \
	echo 'turlo-storage = { path = "vendor/turlo/packages/storage" }' >>terlan.toml; \
	"$$TERLC" run scripts/CheckFiles.terls

docs: docs-packages
	"$(COMPILER)" doc src/turlo --format markdown --out-dir _build/docs
	"$(COMPILER)" doc src/turlo --format json --out-dir _build/docs
	"$(COMPILER)" run scripts/CheckDocs.terls
	@{ printf '\n## Optional packages\n\n'; for part in $(OPTIONAL_PACKAGES); do \
		printf -- '- [turlo-%s](../../packages/%s/_build/docs/README.md)\n' "$$part" "$$part"; \
	done; } >> _build/docs/README.md

check: tasks-packages migration-tool docs
	"$(COMPILER)" check scripts/Model.terls
	"$(COMPILER)" check tests/Models.terls
	cd examples/providers && "$(COMPILER)" check scripts/CheckProviders.terls
	"$(COMPILER)" check .
	cd $(TASKS) && "$(COMPILER)" check .
	cd $(TASKS) && TERLC="$(COMPILER)" ../../bin/turlo migrate validate
	cd $(TASKS) && "$(COMPILER)" check scripts/VerifySchedule.terls
	cd $(TASKS) && "$(COMPILER)" check scripts/VerifyRecovery.terls
	cd $(TASKS) && "$(COMPILER)" check scripts/VerifyWorkflow.terls
	cd $(TASKS) && "$(COMPILER)" check scripts/VerifyCrash.terls
	cd $(TASKS) && "$(COMPILER)" check scripts/Console.terls
	cd $(TASKS) && "$(COMPILER)" check scripts/VerifyCommands.terls
	cd $(TASKS) && "$(COMPILER)" check scripts/CheckComposition.terls
	cd $(TASKS) && "$(COMPILER)" check scripts/CheckTestClient.terls
	cd $(TASKS) && "$(COMPILER)" check scripts/CheckListing.terls
	cd $(TASKS) && "$(COMPILER)" check scripts/CheckResource.terls
	cd $(TASKS) && "$(COMPILER)" check scripts/VerifyReads.terls
	cd $(TASKS) && "$(COMPILER)" check scripts/VerifyPagination.terls
	cd $(TASKS) && "$(COMPILER)" check scripts/VerifyRecords.terls
	cd $(TASKS) && "$(COMPILER)" check scripts/VerifySeeds.terls
	"$(COMPILER)" check tests/Preview.terls
	"$(COMPILER)" check tests/Quota.terls
	"$(COMPILER)" check tests/OpenApi.terls
	"$(COMPILER)" check tests/OpenApiRoutes.terls
	"$(COMPILER)" check tests/Routes.terls
	"$(COMPILER)" check tests/RouteComposition.terls
	"$(COMPILER)" check tests/Pagination.terls
	"$(COMPILER)" check tests/Parameters.terls
	"$(COMPILER)" check tests/Multipart.terls
	"$(COMPILER)" check tests/VerifyUploads.terls
	cd tests/uploads && "$(COMPILER)" check .
	"$(COMPILER)" check tests/Cursors.terls
	"$(COMPILER)" check tests/Records.terls
	"$(COMPILER)" check tests/Queries.terls
	"$(COMPILER)" check tests/regressions/ScopedDelete.terls
	"$(COMPILER)" check tests/regressions/DefaultedUpsert.terls
	"$(COMPILER)" check tests/regressions/InlineOperands.terls
	"$(COMPILER)" check tests/ServicesTest.terl
	"$(COMPILER)" check tests/BroadcastTest.terl
	"$(COMPILER)" check tests/CheckProcesses.terls
	"$(COMPILER)" check tests/CheckHttpClient.terls
	"$(COMPILER)" check tests/CheckStreams.terls
	"$(COMPILER)" check tests/QueueTest.terl
	"$(COMPILER)" check tests/QueueCli.terls
	"$(COMPILER)" check tests/SchedulingTest.terl
	"$(COMPILER)" check tests/WorkflowsTest.terl
	"$(COMPILER)" check tests/PolicyTest.terl
	"$(COMPILER)" check tests/RateLimitsTest.terl
	cd examples/middleware && "$(COMPILER)" check scripts/CheckBrowser.terls
	"$(COMPILER)" check tests/ScheduleCli.terls
	"$(COMPILER)" check tests/Factories.terls
	"$(COMPILER)" check tests/FactoryIdentifiers.terls
	"$(COMPILER)" check tests/FactoryText.terls
	"$(COMPILER)" check tests/FixtureSeries.terls
	"$(COMPILER)" check tests/SharedFixtures.terls
	"$(COMPILER)" check tests/FactoryNumbers.terls
	"$(COMPILER)" check tests/FactoryDates.terls
	"$(COMPILER)" check tests/FactoryStates.terls
	"$(COMPILER)" check tests/Seeds.terls
	"$(COMPILER)" check tests/JsonValues.terls
	"$(COMPILER)" check tests/JsonRules.terls
	"$(COMPILER)" check tests/Requests.terls
	"$(COMPILER)" check tests/Links.terls
	"$(COMPILER)" check tests/Endpoint.terls
	"$(COMPILER)" check tests/Responses.terls
	"$(COMPILER)" check tests/Startup.terls
	"$(COMPILER)" check tests/Bootstrap.terls
	"$(COMPILER)" check tests/Scopes.terls
	"$(COMPILER)" check tests/Commands.terls
	"$(COMPILER)" check tests/Discovery.terls
	"$(COMPILER)" check examples/middleware
	"$(COMPILER)" check tests/Middleware.terls
	cd examples/middleware && "$(COMPILER)" check scripts/CheckFilters.terls
	cd examples/middleware && "$(COMPILER)" check scripts/CheckTestClient.terls
	cd examples/middleware && "$(COMPILER)" check scripts/CheckValidation.terls
	cd examples/middleware && "$(COMPILER)" check scripts/CheckViews.terls
	cd examples/middleware && "$(COMPILER)" check scripts/CheckValidationContract.terls
	cd examples/middleware && "$(COMPILER)" check scripts/CheckRoutes.terls
	cd examples/middleware && "$(COMPILER)" check scripts/CheckContext.terls
	cd examples/middleware && "$(COMPILER)" check scripts/CheckChannels.terls
	cd examples/middleware && "$(COMPILER)" check scripts/CheckDeadline.terls
	cd examples/middleware && "$(COMPILER)" check scripts/CheckOverload.terls
	cd examples/middleware && "$(COMPILER)" check scripts/CheckComposition.terls
	cd examples/middleware && "$(COMPILER)" check scripts/CheckGreeting.terls
	"$(COMPILER)" check tests/Migrations.terls
	"$(COMPILER)" check scripts/New.terls
	"$(COMPILER)" check tests/New.terls

build: tasks-packages
	cd $(TASKS) && "$(COMPILER)" build .

test: build test-features test-processes test-http-client test-streams test-providers test-startup test-composition test-client test-pagination test-records test-queries test-services test-queue test-schedule test-workflows test-browser test-factories test-seeds test-json test-openapi test-routes test-migrations test-new test-middleware test-middleware-deadline test-middleware-composition
	@env -u TERLAN_DATABASE_URL -u TURLO_DB_FIXTURE $(MAKE) --no-print-directory test-http test-http-unconfigured test-http-invalid

.PHONY: test-services test-queue test-schedule test-schedule-db
test-services:
	"$(COMPILER)" test tests/ServicesTest.terl
	"$(COMPILER)" test tests/BroadcastTest.terl

test-queue:
	"$(COMPILER)" test tests/QueueTest.terl
	"$(COMPILER)" run tests/QueueCli.terls

.PHONY: test-workflows test-workflows-db
test-workflows:
	"$(COMPILER)" test tests/WorkflowsTest.terl

test-schedule: tasks-packages
	"$(COMPILER)" test tests/SchedulingTest.terl
	TERLC="$(COMPILER)" "$(COMPILER)" run tests/ScheduleCli.terls

test-openapi:
	"$(COMPILER)" run tests/Endpoint.terls
	"$(COMPILER)" run tests/OpenApiRoutes.terls
	TERLC="$(COMPILER)" "$(COMPILER)" run tests/OpenApi.terls
	cd examples/middleware && "$(COMPILER)" run scripts/CheckValidationContract.terls

.PHONY: test-model-links
test-model-links: inventory-packages
	cd examples/inventory && "$(COMPILER)" run scripts/CheckLinks.terls --out-dir _build/check-links

test-routes: test-route-composition test-links test-model-links test-links-http
	TERLC="$(COMPILER)" "$(COMPILER)" run tests/Routes.terls

.PHONY: test-links-http
test-links-http:
	@set -eu; \
	$(server_fixture); \
	root="$$PWD"; cli="$$root/bin/turlo"; export TERLC="$(COMPILER)" TURLO_LINK_KEY=$$(openssl rand -hex 32); \
	mkdir "$$fixture/app"; cp -R tests/links/src tests/links/scripts "$$fixture/app/"; \
	sed 's|path = "../.."|path = "'"$$root"'"|' tests/links/terlan.toml > "$$fixture/app/terlan.toml"; \
	cd "$$fixture/app"; $(serve_generated_app); \
	"$$TERLC" run scripts/Check.terls --out-dir "$$fixture/check" -- "$$url" || { tail -n 12 "$$log" >&2; exit 1; }

.PHONY: test-route-composition
test-route-composition:
	"$(COMPILER)" run tests/Resources.terls
	"$(COMPILER)" run tests/RouteComposition.terls

.PHONY: test-composition
test-composition: tasks-packages
	cd $(TASKS) && "$(COMPILER)" run scripts/CheckComposition.terls

.PHONY: test-client
test-client: tasks-packages
	cd $(TASKS) && "$(COMPILER)" run scripts/CheckTestClient.terls
	cd $(TASKS) && "$(COMPILER)" run scripts/CheckListing.terls
	cd $(TASKS) && "$(COMPILER)" run scripts/CheckResource.terls

.PHONY: test-requests test-responses test-links test-identity test-identity-http
test: test-requests test-identity test-identity-http
.PHONY: test-abilities test-cookies test-session-store test-plugin-errors test-account-flows test-events test-parallel
test: test-abilities test-cookies test-session-store test-plugin-errors test-account-flows test-events test-parallel
test-session-store: contract_script := SessionStore
test-plugin-errors: contract_script := PluginErrors
test-parallel: contract_script := Tasks
test-events: contract_script := Events
test-account-flows: contract_script := AccountFlows
test-cookies: contract_script := Cookies
test-abilities: contract_script := Abilities
test-identity: contract_script := Identity
test-requests: contract_script := Requests
test-responses: contract_script := Responses
test-links: contract_script := Links
test-requests test-responses test-links test-identity test-abilities test-cookies test-session-store test-plugin-errors test-account-flows test-events test-parallel:
	@set -eu; \
	root=$$(mktemp -d); trap 'rm -r -- "$$root"' EXIT; \
	export TERLC="$(COMPILER)"; \
	bin/turlo new "$$root/orders" --database postgres; \
	cp tests/$(contract_script).terls "$$root/orders/scripts/"; \
	cd "$$root/orders"; "$$TERLC" run scripts/$(contract_script).terls --out-dir _build/contracts

.PHONY: test-parallel-http
test-parallel-http:
	@set -eu; \
	$(server_fixture); \
	root="$$PWD"; cli="$$root/bin/turlo"; export TERLC="$(COMPILER)" TURLO_TASK_ROOT="$$fixture"; \
	export TERLAN_SERVE_RUNTIME_STATE_ROOT="$$fixture"; \
	mkdir "$$fixture/app"; cp -R tests/background/src tests/background/scripts "$$fixture/app/"; \
	sed "s|path = \"../..\"|path = \"$$root\"|" tests/background/terlan.toml > "$$fixture/app/terlan.toml"; \
	cd "$$fixture/app"; $(serve_generated_app); \
	"$$TERLC" run scripts/Check.terls --out-dir "$$fixture/check" -- "$$url" || { tail -n 15 "$$log" >&2; exit 1; }

test-identity-http:
	@set -eu; \
	$(server_fixture); \
	export TURLO_COOKIE_KEY=$$(openssl rand -base64 32 | tr '+/' '-_' | tr -d '='); \
	cli="$$PWD/bin/turlo"; export TERLC="$(COMPILER)" TERLAN_SERVE_RUNTIME_STATE_ROOT="$$fixture"; \
	cd tests/identity; $(serve_generated_app); \
	"$$TERLC" run scripts/Check.terls --out-dir "$$fixture/check" -- "$$url" || { tail -n 12 "$$log" >&2; exit 1; }

.PHONY: test-pagination test-parameters test-multipart test-multipart-http
test: test-multipart test-multipart-http
test-multipart:
	"$(COMPILER)" run tests/Multipart.terls --out-dir _build/multipart

test-multipart-http:
	@set -eu; \
	$(server_fixture); \
	root="$$PWD"; cli="$$root/bin/turlo"; export TERLC="$(COMPILER)" TERLAN_SERVE_UPLOAD_ROOT="$$fixture/uploads"; \
	mkdir "$$fixture/uploads" "$$fixture/app"; cp -R tests/uploads/src "$$fixture/app/"; \
	sed "s|path = \"../..\"|path = \"$$root\"|" tests/uploads/terlan.toml > "$$fixture/app/terlan.toml"; \
	cd "$$fixture/app"; $(serve_generated_app); \
	cd "$$root"; "$(COMPILER)" run tests/VerifyUploads.terls --out-dir "$$fixture/check" -- "$$url" "$$fixture" || { cat "$$log" >&2; exit 1; }

test-parameters:
	"$(COMPILER)" run tests/Parameters.terls

test-pagination: test-parameters
	"$(COMPILER)" run tests/Pagination.terls
	"$(COMPILER)" run tests/Cursors.terls
	"$(COMPILER)" run tests/Chunks.terls
	"$(COMPILER)" run tests/Keysets.terls

.PHONY: test-responses-http
test-db-contracts: test-responses-http
test-json: test-responses

test-responses-http:
	@set -eu; \
	$(server_fixture); \
	root="$$PWD"; cli="$$root/bin/turlo"; export TERLC="$(COMPILER)"; \
	mkdir "$$fixture/app" "$$fixture/client"; \
	cp -R tests/replies/src tests/replies/scripts "$$fixture/app/"; \
	sed "s|path = \"../..\"|path = \"$$root\"|" tests/replies/terlan.toml > "$$fixture/app/terlan.toml"; \
	cp $(TASKS)/client/package*.json tests/replies/contract.test.ts "$$fixture/client/"; \
	mkdir "$$fixture/reports"; export TERLAN_SERVE_TRUSTED_FILE_ROOTS="$$fixture/reports"; \
	export TURLO_REPORT_FILE="$$fixture/reports/report.bin" TURLO_INCIDENT_LOG="$$fixture/incidents.jsonl"; \
	cd "$$fixture/app"; printf '\000\377\200A\012' > "$$TURLO_REPORT_FILE"; \
	"$$cli" openapi export > "$$fixture/client/api.json"; \
	$(serve_generated_app); \
	cd "$$fixture/client"; npm ci --ignore-scripts --no-audit --no-fund; \
	node_modules/.bin/openapi-typescript api.json -o api.d.ts; \
	node_modules/.bin/tsc --strict --noEmit --module nodenext --target es2022 contract.test.ts; \
	node --experimental-strip-types contract.test.ts "$$url" || { tail -n 12 "$$log" >&2; exit 1; }

.PHONY: test-json test-json-rules
test-json-rules:
	"$(COMPILER)" run tests/JsonRules.terls

test-json: test-json-rules
	"$(COMPILER)" run tests/JsonValues.terls

.PHONY: test-queries
test-queries:
	"$(COMPILER)" run tests/Queries.terls
	"$(COMPILER)" run tests/regressions/ScopedDelete.terls
	"$(COMPILER)" run tests/regressions/DefaultedUpsert.terls
	"$(COMPILER)" run tests/regressions/InlineOperands.terls

.PHONY: test-records
test-records:
	"$(COMPILER)" run tests/Records.terls

.PHONY: test-factories test-seeds
test-factories:
	"$(COMPILER)" run tests/Factories.terls
	"$(COMPILER)" run tests/FactoryIdentifiers.terls
	"$(COMPILER)" run tests/FactoryText.terls
	"$(COMPILER)" run tests/FixtureSeries.terls
	"$(COMPILER)" run tests/SharedFixtures.terls
	"$(COMPILER)" run tests/FactoryNumbers.terls
	"$(COMPILER)" run tests/FactoryDates.terls
	"$(COMPILER)" run tests/FactoryStates.terls

test-seeds: tasks-packages
	TERLC="$(COMPILER)" "$(COMPILER)" run tests/Seeds.terls

.PHONY: test-startup
test-startup:
	"$(COMPILER)" run tests/Startup.terls

test-new:
	TERLC="$(COMPILER)" "$(COMPILER)" run tests/New.terls

test-postgres-verifier:
	@set -eu; \
	$(server_fixture); \
	$(installed_cli_fixture); \
	"$(COMPILER)" run tests/New.terls --out-dir "$$fixture/check" -- "$$cli"

test-migrations: migration-tool
	@env -u TERLAN_DATABASE_URL TERLC="$(COMPILER)" "$(COMPILER)" run tests/Migrations.terls

.PHONY: test-db-compiler-adapter test-db-snapshots test-db-deadline test-db-contracts test-traces-db check-contracts
check-contracts: tasks-packages
	cd $(TASKS)/client && npm ci --ignore-scripts --no-audit --no-fund && TERLC="$(COMPILER)" npm run contracts && npm run check

test-db-contracts: check-contracts
test-db: migration_test_mode := --live
test-db-compiler-adapter: migration_test_mode := --compiler-live
test-db-snapshots: migration_test_mode := --snapshot-live
.PHONY: test-release-db test-diagnostics-db test-features-db test-live-db test-endpoints-db test-live-types-db test-replicas-db test-worker-db test-notifications-db test-cache-db test-journal-db test-jobs-db test-scheduler-db test-accounts-db test-validation-db test-quota-db test-recovery-db test-queue-stats-db test-task-commands-db test-upgrade-db upgrade-fixture
test-db test-db-compiler-adapter test-db-snapshots test-db-deadline test-db-contracts test-traces-db test-quota-db: build
test-worker-db test-task-commands-db test-recovery-db test-schedule-db test-workflows-db test-queue-stats-db: tasks-packages
define start_postgres_fixture
	set -eu; \
	password=$$(openssl rand -hex 24); \
	db=$$(docker run -d --rm -p 127.0.0.1::5432 -e POSTGRES_DB=tasks -e POSTGRES_PASSWORD="$$password" $(POSTGRES_IMAGE) $(PG_STATS)); \
	trap 'docker rm -f "$$db" >/dev/null' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	port=$$(docker port "$$db" 5432/tcp | cut -d: -f2); \
	attempt=0; until docker exec "$$db" pg_isready -h 127.0.0.1 -U postgres -d tasks >/dev/null; do \
		attempt=$$((attempt + 1)); [ "$$attempt" -lt 100 ] || exit 1; sleep 0.2; \
	done; \
	export TERLAN_DATABASE_URL="postgres://postgres:$$password@127.0.0.1:$$port/tasks" TURLO_DB_FIXTURE="$$db"
endef

test-vectors-db test-release-db test-diagnostics-db test-features-db test-live-db test-endpoints-db test-live-types-db test-replicas-db test-worker-db test-notifications-db test-cache-db test-journal-db test-jobs-db test-scheduler-db test-accounts-db test-upgrade-db test-task-commands-db test-extensions-db test-resource-db test-schema-db test-schema-baseline-db $(INVENTORY_DB_TESTS) test-db test-db-compiler-adapter test-db-snapshots test-db-deadline test-db-contracts test-traces-db test-schedule-db test-workflows-db test-quota-db test-recovery-db test-queue-stats-db: migration-tool
	@$(start_postgres_fixture); \
	if [ "$@" = test-vectors-db ]; then ( \
		export TERLC="$(COMPILER)" TERLAN_PACKAGE_CACHE_DIR="$${TERLAN_PACKAGE_CACHE_DIR:-$$PWD/examples/inventory/.terlan/packages}"; \
		app=$$(mktemp -d "$$PWD/examples/embedding.XXXXXXXX"); \
		trap 'rm -r -- "$$app"' EXIT; \
		mkdir -p "$$app/src/inventory" "$$app/db/migrations" "$$app/scripts"; \
		cp examples/inventory/terlan.toml examples/inventory/terlan.lock "$$app/"; \
		cp examples/inventory/scripts/Migrate.terls tests/vectors/VerifyVectors.terls "$$app/scripts/"; \
		cp tests/vectors/*.sql "$$app/db/migrations/"; cp tests/vectors/models "$$app/db/"; \
		cd "$$app"; ../../bin/turlo migrate; ../../bin/turlo migrate snapshot; \
		../../bin/turlo model generate; ../../bin/turlo model check; \
		"$(COMPILER)" run scripts/VerifyVectors.terls --out-dir _build/verify-vectors; \
	); exit 0; fi; \
	if [ -n "$(filter $@,test-endpoints-db test-live-types-db test-replicas-db)" ]; then ( \
		$(server_fixture); \
		$(installed_cli_fixture); \
		export TERLAN_SERVE_RUNTIME_STATE_ROOT="$$fixture"; suite="$$PWD/tests/tickets"; \
		if [ "$@" != test-endpoints-db ]; then export TURLO_DB_CATALOG_ROOT="$$fixture"; suite="$$PWD/tests/stock"; fi; \
		"$$cli" new "$$fixture/tickets" --database postgres; \
		cp "$$suite"/*.terl "$$fixture/tickets/src/tickets/"; \
		sed -i '/^module tickets.Http./a import tickets.Tickets.' "$$fixture/tickets/src/tickets/Http.terl"; \
		sed -i 's/Ok(app) -> app.router()/Ok(app) -> Tickets.mount(app.router())/;s/declared.plugins.router(routes(declared))/Tickets.mount(declared.plugins.router(routes(declared)))/' "$$fixture/tickets/src/tickets/Http.terl"; \
		cp -R "$$suite/views" "$$fixture/tickets/"; \
		cd "$$fixture/tickets"; \
		test ! -e turlo; test ! -e vendor/turlo/bin; \
		if [ "$@" != test-endpoints-db ]; then \
			cat web.toml >>terlan.toml; mkdir -p db/migrations; cp "$$suite/models" db/models; cp "$$suite"/*.sql db/migrations/; \
			"$$cli" migrate generate broadcast vendor/turlo/scripts/Broadcast.terls; \
			"$$cli" migrate; "$$cli" migrate snapshot; "$$cli" model generate; \
		fi; \
		"$$cli" build; cli="$$PWD/_build/bin/tickets"; \
		if [ "$@" = test-replicas-db ]; then node "$$suite/Replicas.mts" "$$cli"; exit 0; fi; \
		$(serve_generated_app); \
		if [ "$@" = test-live-types-db ]; then node "$$suite/Check.mts" "$$url"; \
		else "$$TERLC" run "$$suite/Check.terls" --out-dir "$$fixture/check" -- "$$url"; fi; \
	); exit 0; fi; \
	if [ "$@" = test-live-db ]; then ( \
		$(server_fixture); \
		export TERLC="$(COMPILER)"; vm=$$(dirname "$(TERLAN_COMPILER)")/terlan-vm; \
		test_client="$$PWD/tests/live/Transport.mts"; \
		bin/turlo new "$$fixture/orders" --database postgres; \
		cp tests/live/Live.terl "$$fixture/orders/src/orders/"; \
		sed -i '/^module orders.Http\./a import orders.Live.' "$$fixture/orders/src/orders/Http.terl"; \
		sed -i 's/Ok(app) -> app.router()/Ok(app) -> Live.mount(app.router(), environment)/;s/declared.plugins.router(routes(declared))/Live.mount(declared.plugins.router(routes(declared)), Map[String, String]())/' "$$fixture/orders/src/orders/Http.terl"; \
		cp tests/live/Check.terls "$$fixture/orders/scripts/"; \
		cd "$$fixture/orders"; \
		./turlo migrate generate broadcast vendor/turlo/scripts/Broadcast.terls; \
		./turlo migrate; \
		"$$TERLC" run scripts/Check.terls --out-dir _build/live -- setup; \
		image=_build/live/vm/scripts_Check.tvm; \
		"$$vm" run "$$image" --script-eval -- writer east & east=$$!; \
		status=0; "$$vm" run "$$image" --script-eval -- writer west || status=1; \
		wait "$$east" || status=1; test "$$status" = 0; \
		"$$vm" run "$$image" --script-eval -- window; \
		./turlo build; \
		node "$$test_client" "$$vm" _build/live/vm/scripts_Check.tvm "$$fixture"; \
	); exit 0; fi; \
	if [ "$@" = test-worker-db ]; then ( \
		root=$$(mktemp -d); trap 'rm -r -- "$$root"' EXIT; \
		vm=$$(dirname "$(TERLAN_COMPILER)")/terlan-vm; \
		"$(COMPILER)" run scripts/Jobs.terls --out-dir "$$root/schema" > "$$root/jobs.sql"; \
		docker exec -i "$$db" psql -U postgres -d tasks -v ON_ERROR_STOP=1 < "$$root/jobs.sql"; \
		cd $(TASKS); \
		"$(COMPILER)" run scripts/VerifyQueueCrash.terls --out-dir "$$root/worker" -- setup; \
		image="$$root/worker/vm/scripts_VerifyQueueCrash.tvm"; \
		for kind in task.created task.closed; do \
			echo "Stopping worker on $$kind"; \
			export TURLO_WORKER_READY="$$root/$$kind"; \
			"$$vm" run "$$image" --script-eval -- pause 2>"$$root/worker.err" & pid=$$!; \
			attempt=0; until [ -s "$$TURLO_WORKER_READY" ]; do \
				kill -0 "$$pid" || { cat "$$root/worker.err"; wait "$$pid"; exit 1; }; \
				attempt=$$((attempt + 1)); [ "$$attempt" -lt 300 ] || { kill -TERM "$$pid"; wait "$$pid"; exit 1; }; sleep 0.05; \
			done; \
			kill -TERM "$$pid"; if wait "$$pid"; then exit 1; fi; \
			grep -q 'stopped shard .* after signal 15' "$$root/worker.err" || { cat "$$root/worker.err"; exit 1; }; \
			[ "$$(cat "$$TURLO_WORKER_READY")" = "$$kind" ]; \
			"$$vm" run "$$image" --script-eval -- resume; \
		done; \
		"$$vm" run "$$image" --script-eval -- verify; \
	); exit 0; fi; \
	if [ "$@" = test-diagnostics-db ] || [ "$@" = test-features-db ] || [ "$@" = test-notifications-db ] || [ "$@" = test-cache-db ] || [ "$@" = test-journal-db ] || [ "$@" = test-jobs-db ] || [ "$@" = test-scheduler-db ]; then ( \
		root=$$(mktemp -d); trap 'rm -r -- "$$root"' EXIT; \
		export TERLC="$(COMPILER)"; \
		bin/turlo new "$$root/orders" --database postgres; \
		feature=Jobs; if [ "$@" = test-scheduler-db ]; then feature=Scheduler; fi; \
		if [ "$@" = test-journal-db ]; then feature=Workflows; fi; \
		if [ "$@" = test-cache-db ]; then feature=Cache; fi; \
		if [ "$@" = test-features-db ]; then feature=Features; fi; \
		if [ "$@" = test-diagnostics-db ]; then feature=Diagnostics; fi; \
		if [ "$@" = test-notifications-db ]; then feature=Notifications; fi; \
		cp tests/$${feature}.terls "$$root/orders/scripts/"; \
		cd "$$root/orders"; \
		if [ "$@" = test-features-db ]; then $(features_fixture); exit 0; fi; \
		if [ "$@" = test-diagnostics-db ]; then \
			./turlo migrate generate jobs vendor/turlo/scripts/Jobs.terls; \
			./turlo migrate generate scheduler vendor/turlo/scripts/Scheduler.terls; \
		fi; \
		if [ "$@" = test-notifications-db ]; then \
			echo 'turlo-notifications = { path = "vendor/turlo/packages/notifications" }' >>terlan.toml; \
			./turlo migrate generate jobs vendor/turlo/scripts/Jobs.terls; \
		fi; \
		if [ "$@" = test-journal-db ]; then ./turlo make resource Receipt receipts operation:text; fi; \
		./turlo migrate generate $$(echo "$$feature" | tr A-Z a-z) vendor/turlo/scripts/$${feature}.terls; \
		./turlo migrate; \
		if [ "$@" = test-cache-db ]; then $(cache_fixture); exit 0; fi; \
		if [ "$@" = test-journal-db ]; then $(journal_fixture); exit 0; fi; \
		"$$TERLC" run scripts/$${feature}.terls --out-dir _build/verify-$$feature; \
		if [ "$@" = test-diagnostics-db ]; then \
			./turlo command trace:show request-42 >"$$root/report"; \
			grep -q job.failed "$$root/report"; grep -q job.processed "$$root/report"; \
			if grep -q private- "$$root/report"; then exit 1; fi; \
		fi; \
	); exit 0; fi; \
	if [ "$@" = test-accounts-db ]; then ( \
		$(server_fixture); \
		export TERLC="$(COMPILER)" TERLAN_SERVE_RUNTIME_STATE_ROOT="$$fixture"; \
		cli="$$PWD/bin/turlo"; \
		"$$cli" new "$$fixture/members" --database postgres; \
		mv "$$fixture/members/src/members/Main.terl" "$$fixture/GeneratedConsole.terl"; \
		cp tests/accounts/Http.terl "$$fixture/members/src/members/Http.terl"; \
		cp tests/accounts/Check.terls "$$fixture/members/scripts/Check.terls"; \
		cd "$$fixture/members"; \
		./turlo migrate generate accounts vendor/turlo/scripts/Accounts.terls; \
		./turlo migrate; \
		cli="$$PWD/turlo"; $(serve_generated_app); \
		"$$TERLC" run scripts/Check.terls --out-dir "$$fixture/check" -- "$$url" || { tail -n 12 "$$log" >&2; exit 1; }; \
	); exit 0; fi; \
	if [ "$@" = test-upgrade-db ]; then \
		$(MAKE) --no-print-directory upgrade-fixture; exit 0; \
	fi; \
	if [ "$@" = test-task-commands-db ]; then \
		$(MAKE) --no-print-directory migrate; \
		cd $(TASKS) && "$(COMPILER)" run scripts/VerifyCommands.terls --out-dir _build/verify-commands; \
		exit 0; \
	fi; \
	if [ "$@" = test-release-db ]; then ( $(release_fixture) ); exit 0; fi; \
	if [ "$@" = test-resource-db ]; then \
		$(MAKE) --no-print-directory resource-fixture; exit 0; \
	elif [ "$@" = test-extensions-db ]; then ( \
		$(server_fixture); \
		export TERLC="$(COMPILER)"; cli="$$PWD/bin/turlo"; \
		cd examples/providers; \
		"$$cli" migrate generate status_history --package "$$fixture/history"; \
		cd ../inventory; \
		"$$cli" migrate apply "$$fixture/history"; \
		docker exec "$$db" psql -v ON_ERROR_STOP=1 -U postgres -d tasks -Atc \
			"INSERT INTO status_history(label) VALUES ('ready') RETURNING id,label" | grep -Fx '1|ready'; \
	); exit 0; \
	elif [ "$@" = test-schema-baseline-db ]; then \
		TERLC="$(COMPILER)" "$(COMPILER)" run tests/SchemaMigrations.terls --out-dir _build/schema-baseline -- --baseline; \
		exit 0; \
	elif [ "$@" = test-schema-db ]; then \
		TERLC="$(COMPILER)" "$(COMPILER)" run tests/SchemaMigrations.terls --out-dir _build/schema-migrations; \
		exit 0; \
	elif [ -n "$(filter $@,$(INVENTORY_DB_TESTS))" ]; then \
		cli="$$PWD/bin/turlo"; \
		cd examples/inventory; export TERLC="$(COMPILER)"; \
		../../bin/turlo migrate; \
		../../bin/turlo migrate snapshot --check; \
		docker exec -i "$$db" psql -v ON_ERROR_STOP=1 -U postgres -d tasks < tests/fixture.sql; \
		if [ "$@" = test-events-db ]; then "$(COMPILER)" run scripts/VerifyCommit.terls --out-dir _build/verify-commit; exit 0; fi; \
		if [ "$@" = test-documents-db ]; then "$(COMPILER)" run scripts/VerifyDocuments.terls --out-dir _build/verify-documents; exit 0; fi; \
		if [ "$@" = test-unions-db ]; then "$(COMPILER)" run scripts/VerifyUnions.terls --out-dir _build/verify-unions; exit 0; fi; \
		if [ "$@" = test-sql-sessions-db ]; then \
			$(sql_sessions_fixture); \
			exit 0; \
		fi; \
		if [ "$@" = test-calculations-db ]; then \
			"$(COMPILER)" run scripts/VerifyCalculations.terls --out-dir _build/verify-calculations; \
			"$(COMPILER)" run scripts/VerifyFunctionSignatures.terls --out-dir _build/verify-function-signatures; \
			"$(COMPILER)" run scripts/VerifyOperators.terls --out-dir _build/verify-operators; \
			"$(COMPILER)" run scripts/VerifyScalarSelections.terls --out-dir _build/verify-scalar-selections; \
			"$(COMPILER)" run scripts/VerifyExpressions.terls --out-dir _build/verify-expressions; \
			"$(COMPILER)" run scripts/VerifyGroupedCalculations.terls --out-dir _build/verify-grouped-calculations; \
			"$(COMPILER)" run scripts/VerifyRelationWrites.terls --out-dir _build/verify-relation-writes; \
			exit 0; \
		fi; \
		if [ "$@" = test-validation-db ]; then "$(COMPILER)" run scripts/VerifyDatabaseRules.terls --out-dir _build/verify-database-rules; exit 0; fi; \
		if [ "$@" = test-inventory-deadline ]; then ( \
			$(server_fixture); \
			root=$$(cd ../.. && pwd); \
			export TERLAN_PACKAGE_CACHE_DIR="$${TERLAN_PACKAGE_CACHE_DIR:-$$PWD/.terlan/packages}"; \
			export TERLAN_SERVE_REQUEST_TIMEOUT_MS=1200; \
			mkdir "$$fixture/inventory"; \
			cp -R src db terlan.lock "$$fixture/inventory/"; \
			sed "s|path = \"../..\"|path = \"$$root\"|" terlan.toml > "$$fixture/inventory/terlan.toml"; \
			cp tests/deadline/Http.terl "$$fixture/inventory/src/inventory/Http.terl"; \
			cd "$$fixture/inventory"; \
			$(serve_generated_app); \
			cd "$$root"; \
			"$(COMPILER)" run tests/Preview.terls --out-dir "$$fixture/check" -- "$$url" --inventory-deadline "$$db"; \
		); elif [ "$@" = test-inventory-http ]; then ( \
			$(server_fixture); \
			export TURLO_INVENTORY_PROJECT=alpha TURLO_INVENTORY_TOKEN_SHA256=c91c18c44c7a3fcb7d4edb01184153c54a75a109647867cb823e8b1383fd454e; \
			$(serve_generated_app); \
			cd ../..; \
			"$(COMPILER)" run tests/Preview.terls --out-dir "$$fixture/check" -- "$$url" --inventory; \
		); else \
			docker exec "$$db" createdb -U postgres -T tasks reports; \
			export TURLO_REPORTS_URL="postgres://postgres:$$password@127.0.0.1:$$port/reports"; \
			"$(COMPILER)" run scripts/VerifyConnections.terls --out-dir _build/verify-connections; \
			"$(COMPILER)" run scripts/VerifyReports.terls --out-dir _build/verify-reports; \
			"$(COMPILER)" run scripts/VerifyTupleRows.terls --out-dir _build/verify-tuple-rows; \
			"$(COMPILER)" run scripts/VerifySharedRows.terls --out-dir _build/verify-shared-rows; \
			"$(COMPILER)" run scripts/VerifyReturning.terls --out-dir _build/verify-returning; \
			"$(COMPILER)" run scripts/VerifyConflict.terls --out-dir _build/verify-conflict; \
			if [ "$@" = test-postgres-db ]; then \
				"$(COMPILER)" run scripts/VerifyTransactions.terls --out-dir _build/verify-transactions; \
				exit 0; \
			fi; \
			"$(COMPILER)" run scripts/VerifyScopedReports.terls --out-dir _build/verify-scoped-reports; \
			"$(COMPILER)" run scripts/VerifyReferences.terls --out-dir _build/verify-references; \
			"$(COMPILER)" run scripts/VerifyProjections.terls --out-dir _build/verify-projections; \
			"$(COMPILER)" run scripts/VerifyWorkerLifetime.terls --out-dir _build/verify-worker-lifetime; \
			"$(COMPILER)" run scripts/VerifyAggregates.terls --out-dir _build/verify-aggregates; \
			"$(COMPILER)" run scripts/VerifyMeasurements.terls --out-dir _build/verify-measurements; \
			"$(COMPILER)" run scripts/VerifyMeasurementOrder.terls --out-dir _build/verify-measurement-order; \
			"$(COMPILER)" run scripts/VerifyGroups.terls --out-dir _build/verify-groups; \
			"$(COMPILER)" run scripts/VerifyUnions.terls --out-dir _build/verify-unions; \
			"$(COMPILER)" run scripts/VerifySubqueries.terls --out-dir _build/verify-subqueries; \
			"$(COMPILER)" run scripts/VerifyCalculations.terls --out-dir _build/verify-calculations; \
			"$(COMPILER)" run scripts/VerifyFunctionSignatures.terls --out-dir _build/verify-function-signatures; \
			"$(COMPILER)" run scripts/VerifyOperators.terls --out-dir _build/verify-operators; \
			"$(COMPILER)" run scripts/VerifyScalarSelections.terls --out-dir _build/verify-scalar-selections; \
			"$(COMPILER)" run scripts/VerifyExpressions.terls --out-dir _build/verify-expressions; \
			"$(COMPILER)" run scripts/VerifyGroupedCalculations.terls --out-dir _build/verify-grouped-calculations; \
			"$(COMPILER)" run scripts/VerifyRelationWrites.terls --out-dir _build/verify-relation-writes; \
			"$(COMPILER)" run scripts/VerifyJoins.terls --out-dir _build/verify-joins; \
			"$(COMPILER)" run scripts/VerifyDerived.terls --out-dir _build/verify-derived; \
			"$(COMPILER)" run scripts/VerifyGroupMatches.terls --out-dir _build/verify-group-matches; \
			"$(COMPILER)" run scripts/VerifyJoinGroups.terls --out-dir _build/verify-join-groups; \
			"$(COMPILER)" run scripts/VerifyJoinConditions.terls --out-dir _build/verify-join-conditions; \
			"$(COMPILER)" run scripts/VerifyRelations.terls --out-dir _build/verify-relations; \
			"$(COMPILER)" run scripts/VerifyPaths.terls --out-dir _build/verify-paths; \
			"$(COMPILER)" run scripts/VerifyNested.terls --out-dir _build/verify-nested; \
			"$(COMPILER)" run scripts/VerifyOneToOne.terls --out-dir _build/verify-one-to-one; \
			"$(COMPILER)" run scripts/VerifyManyToMany.terls --out-dir _build/verify-many-to-many; \
			"$(COMPILER)" run scripts/VerifySubjects.terls --out-dir _build/verify-subjects; \
			"$(COMPILER)" run scripts/VerifyFactories.terls --out-dir _build/verify-factories; \
			"$(COMPILER)" run scripts/VerifyPivotFactories.terls --out-dir _build/verify-pivot-factories; \
			"$(COMPILER)" run scripts/VerifySubjectFactories.terls --out-dir _build/verify-subject-factories; \
			"$(COMPILER)" run scripts/VerifyLoadedFactories.terls --out-dir _build/verify-loaded-factories; \
			"$(COMPILER)" run scripts/VerifyCodecs.terls --out-dir _build/verify-codecs; \
			"$(COMPILER)" run scripts/VerifyEmbedded.terls --out-dir _build/verify-embedded; \
			"$(COMPILER)" run scripts/VerifyIdentifiers.terls --out-dir _build/verify-identifiers; \
			"$(COMPILER)" run scripts/VerifyDirectInserts.terls --out-dir _build/verify-direct-inserts; \
			"$(COMPILER)" run scripts/VerifyBulkFactories.terls --out-dir _build/verify-bulk-factories; \
			"$(COMPILER)" run scripts/VerifySharedFixtures.terls --out-dir _build/verify-shared-fixtures; \
			"$(COMPILER)" run scripts/VerifySeeders.terls --out-dir _build/verify-seeders; \
			"$(COMPILER)" run scripts/VerifyOrdering.terls --out-dir _build/verify-ordering; \
			"$(COMPILER)" run scripts/VerifyRanking.terls --out-dir _build/verify-ranking; \
			"$(COMPILER)" run scripts/VerifyScopes.terls --out-dir _build/verify-scopes; \
			"$(COMPILER)" run scripts/VerifyPatterns.terls --out-dir _build/verify-patterns; \
			"$(COMPILER)" run scripts/VerifyFullText.terls --out-dir _build/verify-full-text; \
			"$(COMPILER)" run scripts/VerifyScalarOrder.terls --out-dir _build/verify-scalar-order; \
			"$(COMPILER)" run scripts/VerifyRelatedOrder.terls --out-dir _build/verify-related-order; \
			"$(COMPILER)" run scripts/VerifyShuffle.terls --out-dir _build/verify-shuffle; \
			"$(COMPILER)" run scripts/VerifyPartitions.terls --out-dir _build/verify-partitions; \
			"$(COMPILER)" run scripts/VerifyOffsets.terls --out-dir _build/verify-offsets; \
			"$(COMPILER)" run scripts/VerifyChunkLoads.terls --out-dir _build/verify-chunk-loads; \
			"$(COMPILER)" run scripts/VerifyChunks.terls --out-dir _build/verify-chunks; \
			"$(COMPILER)" run scripts/VerifyKeysets.terls --out-dir _build/verify-keysets; \
			"$(COMPILER)" run scripts/VerifyPageLoads.terls --out-dir _build/verify-page-loads; \
			"$(COMPILER)" run scripts/VerifyCursorPages.terls --out-dir _build/verify-cursor-pages; \
			"$(COMPILER)" run scripts/VerifyStreams.terls --out-dir _build/verify-streams; \
			"$(COMPILER)" run scripts/VerifyStreamCancel.terls --out-dir _build/verify-stream-cancel; \
			"$(COMPILER)" run scripts/VerifyModels.terls --out-dir _build/verify-models; \
			"$(COMPILER)" run scripts/VerifyCopies.terls --out-dir _build/verify-copies; \
			"$(COMPILER)" run scripts/VerifyDocuments.terls --out-dir _build/verify-documents; \
			"$(COMPILER)" run scripts/VerifyUpserts.terls --out-dir _build/verify-upserts; \
			"$(COMPILER)" run scripts/VerifyTimestamps.terls --out-dir _build/verify-timestamps; \
			"$(COMPILER)" run scripts/VerifyTransactions.terls --out-dir _build/verify-transactions; \
			"$(COMPILER)" run scripts/VerifyLocks.terls --out-dir _build/verify-locks; \
			"$(COMPILER)" run scripts/VerifyCommit.terls --out-dir _build/verify-commit; \
			"$(COMPILER)" run scripts/VerifyListeners.terls --out-dir _build/verify-listeners; \
			"$(COMPILER)" run scripts/VerifyDestroy.terls --out-dir _build/verify-destroy; \
			"$(COMPILER)" run scripts/VerifyCreation.terls --out-dir _build/verify-creation; \
			"$(COMPILER)" run scripts/VerifyListenerControl.terls --out-dir _build/verify-listener-control; \
			"$(COMPILER)" run scripts/VerifyUpdates.terls --out-dir _build/verify-updates; \
			"$(COMPILER)" run scripts/VerifyComparisons.terls --out-dir _build/verify-comparisons; \
			"$(COMPILER)" run scripts/VerifyAdjustments.terls --out-dir _build/verify-adjustments; \
			"$(COMPILER)" run scripts/VerifyBulkWrites.terls --out-dir _build/verify-bulk-writes; \
			"$(COMPILER)" run scripts/VerifyInsertFrom.terls --out-dir _build/verify-insert-from; \
			"$(COMPILER)" run scripts/VerifyMatches.terls --out-dir _build/verify-matches; \
			"$(COMPILER)" run scripts/VerifyConditional.terls --out-dir _build/verify-conditional; \
			"$(COMPILER)" run scripts/VerifyConflictIndexes.terls --out-dir _build/verify-conflict-indexes; \
		fi; \
		exit 0; \
	fi; \
	if [ "$@" = test-traces-db ]; then \
		$(MAKE) --no-print-directory migrate; \
		$(MAKE) --no-print-directory test-http test_argument=--traces; \
		exit 0; \
	fi; \
	if [ "$@" = test-db-contracts ]; then \
		$(MAKE) --no-print-directory migrate; \
		$(MAKE) --no-print-directory test-http test_argument=--contracts; \
		exit 0; \
	fi; \
	if [ "$@" = test-queue-stats-db ]; then \
		$(MAKE) --no-print-directory migrate; \
		TERLC="$(COMPILER)" "$(COMPILER)" run tests/Preview.terls -- --queue-stats "$$db"; \
		exit 0; \
	fi; \
	if [ "$@" = test-recovery-db ]; then \
		$(MAKE) --no-print-directory migrate; \
		cd $(TASKS); \
		TERLC="$(COMPILER)" "$(COMPILER)" run scripts/VerifyRecovery.terls; \
		exit 0; \
	fi; \
	if [ "$@" = test-quota-db ]; then \
		$(MAKE) --no-print-directory migrate; \
		TURLO_PREVIEW_PER_MINUTE=2 $(MAKE) --no-print-directory test-http quota_case=first; \
		exit 0; \
	fi; \
	if [ "$@" = test-workflows-db ]; then \
		$(MAKE) --no-print-directory migrate; \
		cd $(TASKS); \
		TERLC="$(COMPILER)" "$(COMPILER)" run scripts/VerifyWorkflow.terls; \
		docker exec "$$db" createdb -U postgres effects; \
		export TURLO_EFFECTS_URL="$${TERLAN_DATABASE_URL%/tasks}/effects"; \
		TERLC="$(COMPILER)" "$(COMPILER)" run scripts/VerifyCrash.terls; \
		exit 0; \
	fi; \
	if [ "$@" = test-schedule-db ]; then \
		$(MAKE) --no-print-directory migrate; \
		cd $(TASKS) && TERLC="$(COMPILER)" "$(COMPILER)" run scripts/VerifySchedule.terls; \
		echo "PostgreSQL schedule overlap, rollback, recovery and replay passed"; \
		exit 0; \
	fi; \
	if [ "$@" = test-db-deadline ]; then \
		$(MAKE) --no-print-directory migrate; \
		TERLAN_SERVE_REQUEST_TIMEOUT_MS=1200 $(MAKE) --no-print-directory test-http test_argument=--db-deadline; \
		exit 0; \
	fi; \
	TERLC="$(COMPILER)" "$(COMPILER)" run tests/Migrations.terls -- $(migration_test_mode) && $(MAKE) --no-print-directory test-http && \
	cd $(TASKS) && "$(COMPILER)" run scripts/VerifyReads.terls && "$(COMPILER)" run scripts/VerifyPagination.terls && "$(COMPILER)" run scripts/VerifyRecords.terls && TERLC="$(COMPILER)" "$(COMPILER)" run scripts/VerifySeeds.terls && "$(COMPILER)" run scripts/VerifyCreation.terls

migrate: tasks-packages migration-tool
	cd $(TASKS) && TERLC="$(COMPILER)" ../../bin/turlo migrate

work-once:
	cd $(TASKS) && TERLC="$(COMPILER)" ../../bin/turlo queue work --once

# A terminated packaged server can leave its extracted worker and interfaces.
# Scope the temporary directory to this test, including recursive quota runs.
define server_fixture
fixture=$$(mktemp -d); \
fixture=$$(cd "$$fixture" && pwd); \
log="$$fixture/server.log"; \
pid=; \
trap 'if [ -n "$$pid" ]; then kill "$$pid" 2>/dev/null || :; wait "$$pid" 2>/dev/null || :; fi; rm -r -- "$$fixture"' EXIT; \
trap 'exit 1' HUP INT TERM; \
export TMPDIR="$$fixture"
endef

define installed_cli_fixture
export TERLC="$(COMPILER)" GIT_ALLOW_PROTOCOL=file TURLO_HOME="$$fixture/kit/share/turlo"; \
unset TERLAN_PACKAGE_CACHE_DIR; \
$(MAKE) --no-print-directory install-cli PREFIX="$$fixture/kit" CLI_OUT="$$fixture/cli"; \
cli="$$fixture/kit/bin/turlo"
endef

define serve_generated_app
"$$cli" serve --host 127.0.0.1 --port 0 --shutdown-grace-ms 1000 >"$$log" 2>&1 & pid=$$!; \
until url=$$(sed -n 's|^terlc serve: \(http://127\.0\.0\.1:[0-9][0-9]*\)$$|\1|p' "$$log") && [ -n "$$url" ]; do \
	kill -0 "$$pid" 2>/dev/null || { cat "$$log" >&2; exit 1; }; sleep 0.1; \
done
endef

.PHONY: test-web
test-web:
	@set -eu; \
	$(server_fixture); \
	export TERLC="$(COMPILER)"; cli="$$PWD/bin/turlo"; smoke="$$PWD/tests/Web.mts"; \
	web="$$PWD/templates/web"; \
	"$$cli" new "$$fixture/shop" --database postgres; \
	cd "$$fixture/shop"; \
	mkdir assets frontend; \
	cp "$$web/index.html" assets/; cp "$$web/react.js" assets/index.js; \
	cp "$$web/health.js" "$$web/app.css" "$$web/main.jsx" frontend/; \
	cat "$$web/bootstrap.toml" >> terlan.toml; \
	npm install --save-exact --ignore-scripts --no-audit --no-fund react@19.3.1 react-dom@19.3.1 bootstrap@5.3.9; \
	npm ci --ignore-scripts --no-audit --no-fund; \
	$(serve_generated_app); \
	node "$$smoke" "$$url"

.PHONY: test-serve
test-serve:
	@set -eu; \
	$(server_fixture); \
	export TERLC="$(COMPILER)"; cli="$$PWD/bin/turlo"; \
	"$$cli" new "$$fixture/stock-api" --database postgres; \
	cd "$$fixture/stock-api"; \
	"$$cli" check; \
	test ! -e scripts/Routes.terls; test ! -e scripts/OpenApi.terls; \
	"$$cli" route list | grep -F '/health'; \
	test "$$(TURLO_APP_NAME=' ' "$$cli" route list --json)" = '[{"method":"GET","name":"","path":"/health"}]'; \
	TURLO_APP_NAME=' ' "$$cli" openapi export | grep -F '"operationId":"health"' >/dev/null; \
	test "$$(TURLO_APP_NAME=' Stock API ' "$$cli" command about)" = 'Stock API'; \
	test "$$("$$cli" command about --help)" = "Show the application name [--json]"; \
	test "$$("$$cli" command about --json)" = '{"name":"stock-api"}'; \
	$(serve_generated_app); \
	test -s _build/terlan-package-build.json; \
	test "$$(curl --disable --noproxy '*' -fsS --max-time 10 "$$url/health")" = '{"status":"ok"}'; \
	kill -TERM "$$pid"; wait "$$pid"; pid=; \
	grep -F 'drain complete' "$$log"; \
	echo 'Generated API check, route discovery, health and shutdown passed'

test-http: test_project := alpha
test-http test-http-unconfigured: test_digest := c91c18c44c7a3fcb7d4edb01184153c54a75a109647867cb823e8b1383fd454e
test-http-unconfigured: test_project :=
test-http-unconfigured: test_argument := --unconfigured
.PHONY: test-http-invalid
test-http-invalid: test_project := alpha
test-http-invalid: test_digest := gggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggg
test-http-invalid: test_argument := --unconfigured
test-http test-http-unconfigured test-http-invalid:
	@set -eu; \
	$(server_fixture); \
	TURLO_TASK_PROJECT="$(test_project)" TURLO_TASK_TOKEN_SHA256="$(test_digest)" $(TASKS)/_build/bin/tasks --host 127.0.0.1 --port 0 >"$$log" 2>&1 & pid=$$!; \
	attempt=0; \
	while :; do \
		url=$$(sed -n 's|^terlc serve: \(http://127\.0\.0\.1:[0-9][0-9]*\)$$|\1|p' "$$log"); \
		[ -z "$$url" ] || break; \
		if ! kill -0 "$$pid" 2>/dev/null || [ "$$attempt" -ge 300 ]; then cat "$$log" >&2; exit 1; fi; \
		attempt=$$((attempt + 1)); sleep 0.1; \
	done; \
	if [ "$(test_argument)" = --contracts ]; then \
		cd $(TASKS)/client && env -u TERLAN_DATABASE_URL -u TURLO_DB_FIXTURE npm test -- "$$url"; \
	elif [ "$(quota_case)" = first ]; then \
		$(MAKE) --no-print-directory test-http quota_case=second peer="$$url"; \
	elif [ "$(quota_case)" = second ]; then \
		"$(COMPILER)" run tests/Quota.terls -- "$(peer)" "$$url" "$$TURLO_DB_FIXTURE"; \
	else \
		"$(COMPILER)" run tests/Preview.terls -- "$$url" $(test_argument) $${TURLO_DB_FIXTURE:+"$$TURLO_DB_FIXTURE"}; \
	fi

serve: build
	$(TASKS)/_build/bin/tasks --host 127.0.0.1 --port 8080

.PHONY: build-middleware test-middleware test-middleware-unit test-middleware-deadline
build-middleware:
	cd examples/middleware && TERLC="$(COMPILER)" ../../bin/turlo build

.PHONY: test-views
test-views:
	cd examples/middleware && "$(COMPILER)" run scripts/CheckViews.terls

test-middleware-unit: test-views
	cd examples/middleware && "$(COMPILER)" run scripts/CheckTestClient.terls
	cd examples/middleware && "$(COMPILER)" run scripts/CheckFilters.terls
	cd examples/middleware && "$(COMPILER)" run scripts/CheckValidation.terls

.PHONY: test-browser test-policy test-broadcast
test-broadcast: build-middleware
test-broadcast: middleware_case := broadcast
test-broadcast: export TURLO_UPDATES_TOKEN_SHA256 := d6a08d690f33d5fee90baa394b0376d2661b08635b53a0332ac8c6f4bc0c8a08
test-policy:
	"$(COMPILER)" test tests/PolicyTest.terl
	"$(COMPILER)" test tests/RateLimitsTest.terl

test-browser: build-middleware test-policy
test-browser: middleware_case := browser
test-browser: export TURLO_BROWSER_TOKEN_SHA256 := 8136e820764c0af7a01868ba480345ccd355c1ccbc10e040b42eb102f4d75c28
.PHONY: test-http-client test-streams test-operations-new
test-http-client test-streams test-operations-new: build-middleware
test-middleware: build-middleware test-middleware-unit
test-middleware-deadline: build-middleware
test-middleware-deadline: middleware_case := deadline
test-middleware-deadline: middleware_timeout := --request-timeout-ms 150
.PHONY: test-overload test-overload-reject test-overload-queue
test: test-overload test-shutdown
test-overload: test-overload-reject test-overload-queue
test-overload-reject test-overload-queue: build-middleware
test-overload-reject: middleware_case := reject
test-overload-queue: middleware_case := queue
.PHONY: test-shutdown test-drain test-expire test-repeat
test-shutdown: test-drain test-expire test-repeat
test-drain test-expire test-repeat: build-middleware
test-drain test-expire test-repeat: middleware_case := reject
test-drain test-repeat: middleware_timeout := --shutdown-grace-ms 5000
test-expire: middleware_timeout := --shutdown-grace-ms 250
test-http-client test-streams test-operations-new test-middleware test-middleware-deadline test-overload-reject test-overload-queue test-browser test-broadcast test-drain test-expire test-repeat:
	@set -eu; \
	$(server_fixture); \
	TERLAN_SERVE_RUNTIME_STATE_ROOT="$$fixture" TURLO_OVERLOAD="$(middleware_case)" examples/middleware/_build/bin/middleware --host 127.0.0.1 --port 0 $(middleware_timeout) >"$$log" 2>&1 & pid=$$!; \
	attempt=0; \
	while :; do \
		url=$$(sed -n 's|^terlc serve: \(http://127\.0\.0\.1:[0-9][0-9]*\)$$|\1|p' "$$log"); \
		[ -z "$$url" ] || break; \
		if ! kill -0 "$$pid" 2>/dev/null || [ "$$attempt" -ge 300 ]; then cat "$$log" >&2; exit 1; fi; \
		attempt=$$((attempt + 1)); sleep 0.1; \
	done; \
	if [ "$@" = test-drain ] || [ "$@" = test-expire ] || [ "$@" = test-repeat ]; then \
		mode="$(patsubst test-%,%,$@)"; \
		(tries=0; until [ -f "$$fixture/ready" ]; do \
			tries=$$((tries+1)); [ "$$tries" -lt 1200 ] || exit 1; sleep 0.05; \
		done; exec curl --disable --silent --noproxy '*' --max-time 6 --write-out '%{http_code}' "$$url/verbs/slow") >"$$fixture/result" & client=$$!; \
		"$(COMPILER)" run tests/Shutdown.terls -- "$$url" "$$pid" "$$fixture" "$$mode" || { kill "$$client" 2>/dev/null || :; cat "$$log" >&2; exit 1; }; \
		status=0; wait "$$client" || status=$$?; \
		wait "$$pid" || { cat "$$log" >&2; exit 1; }; pid=; \
		grep -q '"peakActive": 1' "$$fixture/artifacts/vm-runtime-observability-metrics.json"; \
		case "$$mode" in \
			drain) [ "$$status" = 0 ] && [ "$$(cat "$$fixture/result")" = '{"late":true}200' ] && grep -F 'terlc serve: pressure ' "$$log" && grep -F 'drain complete' "$$log" ;; \
			expire) { [ "$$status" = 52 ] || [ "$$status" = 56 ]; } && grep -F 'grace period expired' "$$log" ;; \
			repeat) { [ "$$status" = 52 ] || [ "$$status" = 56 ]; } && grep -F 'repeated signal' "$$log" ;; \
		esac || { cat "$$fixture/result" "$$log" >&2; exit 1; }; \
	elif [ "$@" = test-operations-new ]; then \
		export TERLC="$(COMPILER)"; \
		bin/turlo new "$$fixture/orders" --database postgres; \
		cp tests/CheckProcesses.terls tests/CheckHttpClient.terls tests/CheckStreams.terls "$$fixture/orders/scripts/"; \
		cd "$$fixture/orders"; \
		"$$TERLC" run scripts/CheckProcesses.terls --out-dir _build/check-processes; \
		"$$TERLC" run scripts/CheckHttpClient.terls --out-dir _build/check-http-client -- "$$url"; \
		"$$TERLC" run scripts/CheckStreams.terls --out-dir _build/check-streams -- "$$url"; \
	elif [ "$@" = test-streams ]; then \
		"$(COMPILER)" run tests/CheckStreams.terls --out-dir "$$fixture/check-streams" -- "$$url"; \
	elif [ "$@" = test-http-client ]; then \
		"$(COMPILER)" run tests/CheckHttpClient.terls --out-dir _build/check-http-client -- "$$url"; \
	elif [ "$(middleware_case)" = broadcast ]; then \
	timeout 45s node tests/Broadcast.mts "$$url" || { cat "$$log" >&2; exit 1; }; \
	elif [ "$(middleware_case)" = deadline ]; then \
	cd examples/middleware && "$(COMPILER)" run scripts/CheckDeadline.terls -- "$$url"; \
	elif [ "$(middleware_case)" = browser ]; then \
	cd examples/middleware && "$(COMPILER)" run scripts/CheckBrowser.terls -- "$$url"; \
	elif [ -n "$(middleware_case)" ]; then \
	(tries=0; until [ -f "$$fixture/ready" ]; do \
		tries=$$((tries+1)); [ "$$tries" -lt 1200 ] || exit 1; sleep 0.05; \
	done; \
	for tick in 1 2 3 4 5 6 7 8 9 10; do sleep 0.1; kill -USR1 "$$pid" || exit 1; done) & sampler=$$!; \
	cd examples/middleware && "$(COMPILER)" run scripts/CheckOverload.terls -- "$$url" "$(middleware_case)" "$$fixture" "$$pid" \
		|| { kill "$$sampler" 2>/dev/null || :; cat "$$log" >&2; exit 1; }; \
	wait "$$sampler"; \
	else TERLC="$(COMPILER)" "$(COMPILER)" run tests/Middleware.terls -- "$$url" && \
	cd examples/middleware && "$(COMPILER)" run scripts/CheckRoutes.terls -- "$$url" && \
	"$(COMPILER)" run scripts/CheckContext.terls -- "$$url" && \
	"$(COMPILER)" run scripts/CheckChannels.terls -- "$$url" && \
	"$(COMPILER)" run scripts/CheckValidation.terls -- "$$url"; fi

.PHONY: test-middleware-composition test-middleware-services test-middleware-default test-middleware-configured test-middleware-invalid
test-middleware-composition: test-middleware-services test-middleware-default test-middleware-configured test-middleware-invalid

test-middleware-services:
	cd examples/middleware && "$(COMPILER)" run scripts/CheckComposition.terls

test-middleware-default: startup_mode := default
test-middleware-configured: startup_mode := configured
test-middleware-configured: startup_name := $(subst x, ,x)startup-example$(subst x, ,x)
test-middleware-invalid: startup_mode := invalid
test-middleware-invalid: startup_name := $(subst x, ,xx)
test-middleware-default test-middleware-configured test-middleware-invalid: build-middleware
	@set -eu; \
	$(server_fixture); \
	if [ "$(startup_mode)" = default ]; then \
		env -u TURLO_APPLICATION_NAME examples/middleware/_build/bin/middleware --host 127.0.0.1 --port 0 >"$$log" 2>&1 & \
	else \
		TURLO_APPLICATION_NAME="$(startup_name)" examples/middleware/_build/bin/middleware --host 127.0.0.1 --port 0 >"$$log" 2>&1 & \
	fi; pid=$$!; \
	attempt=0; \
	while :; do \
		url=$$(sed -n 's|^terlc serve: \(http://127\.0\.0\.1:[0-9][0-9]*\)$$|\1|p' "$$log"); \
		[ -z "$$url" ] || break; \
		if ! kill -0 "$$pid" 2>/dev/null || [ "$$attempt" -ge 300 ]; then cat "$$log" >&2; exit 1; fi; \
		attempt=$$((attempt + 1)); sleep 0.1; \
	done; \
	cd examples/middleware && "$(COMPILER)" run scripts/CheckGreeting.terls -- "$$url" "$(startup_mode)"

.PHONY: test-bootstrap
test-bootstrap:
	"$(COMPILER)" run tests/Bootstrap.terls --out-dir _build/test-bootstrap
	"$(COMPILER)" run tests/Scopes.terls --out-dir _build/test-scopes
	"$(COMPILER)" run tests/Commands.terls --out-dir _build/test-commands
	"$(COMPILER)" run tests/Discovery.terls --out-dir _build/test-discovery

.PHONY: test-resource-db resource-fixture
resource-fixture:
	@set -eu; \
	test -n "$${TURLO_DB_FIXTURE:-}"; \
	$(server_fixture); \
	export TERLC="$(COMPILER)"; cli="$$PWD/bin/turlo"; framework="$$PWD"; \
	"$$cli" new "$$fixture/store" --database postgres; \
	cp tests/ResourceClient.terls.in "$$fixture/store/scripts/ResourceClient.terls"; \
	cd "$$fixture/store"; \
	"$$cli" make resource Widget widgets name:text,quantity:int,active:bool; \
	test ! -e src/store/WidgetResource.terl; \
	if "$$cli" make resource Widget widgets description:text; then exit 1; fi; \
	if "$$cli" make resource Extra extras project:text; then exit 1; fi; \
	cp src/store/Mounted.terl "$$fixture/original"; \
	echo '/** Keep my edits. */' >> src/store/Mounted.terl; \
	if "$$cli" make resource Brand brands label:text; then exit 1; fi; \
	grep -F 'Keep my edits' src/store/Mounted.terl; \
	test ! -e db/resources/Brand.model; \
	cp "$$fixture/original" src/store/Mounted.terl; \
	"$$cli" make resource Brand brands label:text; \
	"$$cli" migrate; "$$cli" migrate snapshot; "$$cli" model generate; \
	"$(COMPILER)" run tests/TestWidget.terls --out-dir _build/test-widget; \
	"$(COMPILER)" run tests/TestBrand.terls --out-dir _build/test-brand; \
	"$(COMPILER)" run scripts/ResourceClient.terls --out-dir _build/test-client; \
	export TURLO_PROJECT=demo TURLO_TOKEN_SHA256=$$(printf 'test-resource-token' | sha256sum | cut -d' ' -f1); \
	$(serve_generated_app); \
	request() { expected=$$1; shift; actual=$$(curl --disable --noproxy '*' -sS --max-time 15 -o "$$fixture/body" -w '%{http_code}' -H 'Content-Type: application/json' -H 'Authorization: Bearer test-resource-token' "$$@"); test "$$actual" = "$$expected" || { cat "$$fixture/body"; exit 1; }; }; \
	widgets="$$url/projects/demo/widgets"; \
	request 422 -d '{"code":"w1"}' "$$widgets"; \
	request 201 -d '{"code":"w1","name":"Cog","quantity":3,"active":true}' "$$widgets"; \
	request 200 "$$widgets"; grep -F '"name":"Cog"' "$$fixture/body"; \
	request 200 "$$widgets/w1"; \
	request 403 "$$url/projects/other/widgets/w1"; \
	request 200 -X PATCH -d '{"quantity":4,"revision":1}' "$$widgets/w1"; \
	grep -F '"revision":2' "$$fixture/body"; \
	request 409 -X DELETE -d '{"revision":1}' "$$widgets/w1"; \
	request 200 -X DELETE -d '{"revision":2}' "$$widgets/w1"; \
	request 404 "$$widgets/w1"; \
	request 201 -d '{"code":"b1","label":"Example"}' "$$url/projects/demo/brands"; \
	echo 'Generated resource CRUD, isolation, conflicts and second registration passed'

.PHONY: test-command-signals
test-command-signals:
	@set -eu; \
	$(server_fixture); \
	export TERLC="$(COMPILER)"; cli="$$PWD/bin/turlo"; \
	mkdir "$$fixture/scripts"; cp tests/CommandWait.terls "$$fixture/scripts/Console.terls"; \
	cd "$$fixture"; \
	for pair in TERM:143 INT:130 HUP:129; do \
		env --default-signal=INT "$$cli" command wait >"$$log" 2>&1 & pid=$$!; \
		until test -s started; do kill -0 "$$pid" 2>/dev/null || { cat "$$log"; exit 1; }; sleep 0.05; done; \
		stage=$$(dirname "$$(cat started)"); group=$$(ps --ppid "$$pid" -o pgid= | tr -d ' '); \
		test -n "$$group"; kill -"$${pair%:*}" "$$pid"; \
		status=0; wait "$$pid" || status=$$?; pid=; \
		test "$$status" = "$${pair#*:}"; test ! -e "$$stage"; test ! -e expired; \
		if ps -eo pgid=,stat= | awk -v group="$$group" '$$1 == group && $$2 !~ /^Z/ {found=1} END {exit !found}'; then exit 1; fi; \
		unlink started; echo "Command $$pair cancelled with no live VM"; \
	done

.PHONY: test-command-aliases
test-command-aliases:
	@set -eu; \
	$(server_fixture); \
	export TERLC="$(COMPILER)"; cli="$$PWD/bin/turlo"; \
	mkdir "$$fixture/scripts"; cp tests/CommandAliases.terls "$$fixture/scripts/Console.terls"; \
	cd "$$fixture"; \
	check_alias() { status=0; "$$cli" "$$@" >"$$log" 2>&1 || status=$$?; test "$$status" = 17 || { cat "$$log"; exit 1; }; }; \
	check_alias queue work --once; check_alias schedule list; check_alias seed 'two words' ''; \
	check_alias trace show a,b; check_alias workflow signal order 1 2 approved; \
	echo 'Application command aliases, literal arguments and exit codes passed'

.PHONY: test-extensions test-extensions-db
test-extensions: migration-tool
	"$(COMPILER)" run tests/Extensions.terls --out-dir _build/test-extensions
	"$(COMPILER)" run tests/PluginLifecycle.terls --out-dir _build/test-plugin-lifecycle
	cd examples/providers && "$(COMPILER)" run scripts/CheckExtensions.terls --out-dir _build/test-extension
	@set -eu; \
	$(server_fixture); \
	export TERLC="$(COMPILER)"; cli="$$PWD/bin/turlo"; cd examples/providers; \
	test "$$(STATUS_LABEL=integrated "$$cli" command status:show)" = integrated; \
	"$$cli" command release:check 0.1.0; \
	status=0; "$$cli" command release:check 0.2.0 || status=$$?; test "$$status" = 1; \
	"$$cli" migrate generate status_history --package "$$fixture/history"; \
	grep -F '"status_history"' "$$fixture"/history/*.sql; \
	"$$cli" migrate validate "$$fixture/history"; \
	if "$$cli" migrate generate status_history --package "$$fixture/history" >"$$log" 2>&1; then exit 1; fi; \
	grep -F 'migration status_history already exists' "$$log"; \
	echo 'Optional package command and migration publication passed'

.PHONY: test-application-shutdown
test-application-shutdown:
	@set -eu; \
	$(server_fixture); \
	mkdir "$$fixture/app"; cp -r tests/lifecycle/src "$$fixture/app/"; \
	sed "s|path = \"../..\"|path = \"$$PWD\"|" tests/lifecycle/terlan.toml >"$$fixture/app/terlan.toml"; \
	project="$$PWD"; cd "$$fixture/app"; \
	"$(COMPILER)" build .; test ! -e offline.log; \
	cp -r _build/.terlan/application/web _build/web; \
	if HOOK_LOG="" TERLAN_SERVE_RUNTIME_STATE_ROOT="$$fixture/rejected" TERLAN_SERVE_TRUSTED_HOST_CAPABILITIES=1 TERLAN_SERVE_RUNTIME_ONLY=1 \
		timeout 30 "$(COMPILER)" serve _build/web --host 127.0.0.1 --port 0 >"$$fixture/rejected.log" 2>&1; then exit 1; fi; \
	grep -Fq 'serve.aot.startup_routes' "$$fixture/rejected.log" || { cat "$$fixture/rejected.log"; exit 1; }; \
	export HOOK_LOG="$$fixture/events"; \
	TERLAN_SERVE_RUNTIME_STATE_ROOT="$$fixture/state" TERLAN_SERVE_TRUSTED_HOST_CAPABILITIES=1 TERLAN_SERVE_RUNTIME_ONLY=1 \
		"$(COMPILER)" serve _build/web --host 127.0.0.1 --port 0 --request-timeout-ms 240000 --shutdown-grace-ms 6000 >"$$log" 2>&1 & pid=$$!; \
	attempt=0; until url=$$(sed -n 's|^terlc serve: \(http://127\.0\.0\.1:[0-9][0-9]*\)$$|\1|p' "$$log") && [ -n "$$url" ]; do \
		attempt=$$((attempt + 1)); if ! kill -0 "$$pid" || [ "$$attempt" -gt 300 ]; then cat "$$log"; exit 1; fi; sleep .1; \
	done; \
	for version in first second; do \
		test "$$(curl -fsS -D "$$fixture/headers" --max-time 5 "$$url/version")" = "$$version"; \
		grep -iq "^x-monitor: $$version[[:space:]]*$$" "$$fixture/headers"; \
		curl -fsS --max-time 245 "$$url/hold" >"$$fixture/$$version.response" & client=$$!; \
		attempt=0; until grep -qx "$$version start" "$$HOOK_LOG" 2>/dev/null; do \
			attempt=$$((attempt + 1)); [ "$$attempt" -lt 100 ] || { cat "$$log"; exit 1; }; sleep .1; \
		done; \
		if [ "$$version" = first ]; then \
			sed -i 's/-> "first"\./-> "second"./' _build/web/src/lifecycle/Http.terl; \
			attempt=0; until [ "$$(curl -fsS --max-time 3 "$$url/version")" = second ]; do \
				attempt=$$((attempt + 1)); [ "$$attempt" -lt 900 ] || { cat "$$log"; exit 1; }; sleep .2; \
			done; \
		else \
			kill -TERM "$$pid"; sleep .3; \
		fi; \
		test "$$(tail -1 "$$HOOK_LOG")" = "$$version start"; touch "$$HOOK_LOG.$$version"; wait "$$client"; \
		attempt=0; until grep -qx "$$version one" "$$HOOK_LOG"; do \
			attempt=$$((attempt + 1)); [ "$$attempt" -lt 100 ] || { cat "$$log" "$$HOOK_LOG"; exit 1; }; sleep .1; \
		done; \
	done; \
	wait "$$pid"; pid=; cd "$$project"; \
	"$(COMPILER)" run tests/VerifyLifecycle.terls --out-dir _build/verify-lifecycle -- "$$fixture" || { cat "$$log" "$$HOOK_LOG"; exit 1; }

.PHONY: test-plugin-install
test: test-plugin-install
test-plugin-install:
	@set -eu; \
	exec </dev/null; \
	$(server_fixture); \
	$(installed_cli_fixture); \
	"$$cli" new "$$fixture/orders" --database postgres; \
	plugin="$$fixture/orders/vendor/status-extension"; mkdir "$$plugin"; \
	cp -R examples/status-extension/src "$$plugin/"; \
	sed 's|path = "../.."|path = "../turlo"|' examples/status-extension/terlan.toml >"$$plugin/terlan.toml"; \
	cp tests/PluginInstall.terls "$$fixture/orders/scripts/"; \
	cd "$$fixture/orders"; \
	echo 'status-extension = { path = "vendor/status-extension" }' >>terlan.toml; \
	sed -i '/^import turlo.foundation/i import status_extension.Status.StatusPage.' src/orders/Plugins.terl; \
	sed -i 's/-> Packages()\.$$/-> Packages().add(StatusPage)./' src/orders/Plugins.terl; \
	mv vendor/turlo/scripts "$$fixture/new-schemas"; \
	(cd vendor/turlo && "$$TURLO_HOME/bin/fingerprint") >vendor/turlo.sha256; \
	sha256sum src/orders/*.terl scripts/*.terls vendor/status-extension/src/*/*.terl terlan.toml terlan.lock >"$$fixture/before"; \
	echo 'local edit' >vendor/turlo/edited; \
	if "$$cli" upgrade >"$$log" 2>&1; then exit 1; fi; grep -F 'snapshot has been edited' "$$log"; \
	grep -Fx 'local edit' vendor/turlo/edited; rm -- vendor/turlo/edited; \
	cp vendor/turlo.sha256 "$$fixture/original.sha256"; \
	auth="$$TURLO_HOME/src/turlo/auth/Auth.terl"; \
	mv "$$auth" "$$fixture/Auth.terl"; \
	if "$$cli" upgrade >"$$log" 2>&1; then cat "$$log"; exit 1; fi; \
	grep -F 'Auth' "$$log" || { cat "$$log"; exit 1; }; \
	mv "$$fixture/Auth.terl" "$$auth"; \
	cmp vendor/turlo.sha256 "$$fixture/original.sha256"; test ! -e vendor/turlo/scripts; \
	modules="$$TURLO_HOME/distribution/modules.list"; \
	cp "$$modules" "$$fixture/modules.list"; \
	sed -i '/^src\/turlo\/auth\/Auth\.terl$$/d' "$$modules"; \
	if "$$cli" upgrade >"$$log" 2>&1; then cat "$$log"; exit 1; fi; \
	grep -F 'turlo.auth.Auth' "$$log" || { cat "$$log"; exit 1; }; \
	mv "$$fixture/modules.list" "$$modules"; \
	cmp vendor/turlo.sha256 "$$fixture/original.sha256"; test ! -e vendor/turlo/scripts; \
	deployment="$$TURLO_HOME/src/turlo/console/Deployment.terl"; \
	cp "$$deployment" "$$fixture/Deployment.terl"; \
	printf '\npub broken_candidate(): Int -> "invalid".\n' >>"$$deployment"; \
	if "$$cli" upgrade >"$$log" 2>&1; then cat "$$log"; exit 1; fi; \
	grep -F 'Deployment.terl' "$$log" || { cat "$$log"; exit 1; }; \
	mv "$$fixture/Deployment.terl" "$$deployment"; \
	cmp vendor/turlo.sha256 "$$fixture/original.sha256"; test ! -e vendor/turlo/scripts; \
	"$$cli" install; "$$cli" upgrade; sha256sum -c "$$fixture/before"; \
	test ! -e turlo; test ! -e vendor/turlo/bin; diff -r "$$fixture/new-schemas" vendor/turlo/scripts; \
	test ! -e vendor/turlo/src/.terlan; \
	"$(COMPILER)" run scripts/PluginInstall.terls --out-dir _build/plugin-test; \
	"$$cli" build; app=_build/bin/orders; \
	STATUS_LABEL=nightly "$$app" status:show | grep -Fx nightly; \
	"$$app" list >"$$fixture/list"; \
	for name in about db:seed status:show package:migration; do grep -Fx "$$name" "$$fixture/list"; done; \
	"$$app" package:migration status_history | grep -F status_history; \
	STATUS_LABEL="$$(printf 'bad\nlabel')" "$$app" route:list --json | grep -F '/status'; \
	"$$app" openapi:export | grep -F readStatus >/dev/null; \
	STATUS_LABEL=online "$$app" --host 127.0.0.1 --port 0 >"$$log" 2>&1 & pid=$$!; \
	until url=$$(sed -n 's|^terlc serve: \(http://127\.0\.0\.1:[0-9][0-9]*\)$$|\1|p' "$$log") && [ -n "$$url" ]; do \
		kill -0 "$$pid" 2>/dev/null || { cat "$$log"; exit 1; }; sleep .1; \
	done; \
	curl --noproxy '*' -fsS --max-time 10 -D "$$fixture/headers" "$$url/status" | grep -Fx '{"status":"online"}'; \
	grep -i '^cache-control: no-store' "$$fixture/headers"

.PHONY: test-distribution
test-distribution:
	@set -eu; \
	$(server_fixture); \
	export TERLC="$(COMPILER)" GIT_ALLOW_PROTOCOL=file; unset TERLAN_PACKAGE_CACHE_DIR; \
	cli="$$PWD/bin/turlo"; "$$cli" new "$$fixture/fresh" --database postgres; \
	diff -r src/turlo "$$fixture/fresh/vendor/turlo/src/turlo"; \
	cd "$$fixture/fresh"; git init -q; git add .; \
	mkdir "$$fixture/clean copy"; git checkout-index --all --prefix="$$fixture/clean copy/"; \
	cd "$$fixture/clean copy"; test ! -e _build; test ! -e .terlan; \
	grep -Fx 'turlo = { path = "vendor/turlo" }' terlan.toml; \
	cp terlan.lock "$$fixture/original.lock"; ./turlo install; cmp terlan.lock "$$fixture/original.lock"; \
	./turlo build; test -x _build/bin/fresh; \
	unset TERLAN_DATABASE_URL TURLO_PROJECT TURLO_TOKEN_SHA256 TURLO_APP_NAME; \
	./turlo config check | grep -Fx 'Configuration valid. Database not configured.'; \
	if TURLO_PROJECT=alpha TURLO_TOKEN_SHA256=do-not-print ./turlo config check --resources >"$$log" 2>&1; then exit 1; fi; \
	grep -F 'Set TURLO_TOKEN_SHA256' "$$log"; if grep -q 'do-not-print' "$$log"; then exit 1; fi; \
	echo 'local edit' >>vendor/turlo/src/turlo/auth/Auth.terl; \
	if ./turlo install >"$$log" 2>&1; then exit 1; fi; grep -F 'framework snapshot changed' "$$log"; \
	if "$$cli" upgrade >"$$log" 2>&1; then exit 1; fi; grep -F 'snapshot has been edited' "$$log"; \
	grep -Fx 'local edit' vendor/turlo/src/turlo/auth/Auth.terl; \
	echo 'Clean checkout, offline install, portable build, configuration and edit protection passed'

# Reconstruct the prior absolute-path starter using its original console.
upgrade-fixture:
	@set -eu; \
	test -n "$${TURLO_DB_FIXTURE:-}"; $(server_fixture); \
	export TERLC="$(COMPILER)" GIT_ALLOW_PROTOCOL=file; unset TERLAN_PACKAGE_CACHE_DIR; \
	framework="$$PWD"; cli="$$framework/bin/turlo"; data="$$framework/tests/upgrade"; \
	"$$cli" new "$$fixture/legacy" --database postgres; cd "$$fixture/legacy"; \
	mv vendor "$$fixture/initial-vendor"; mv turlo "$$fixture/initial-launcher"; \
	sed -i "s|vendor/turlo|$$framework|" terlan.toml; \
	sed 's/__APP__/legacy/g' "$$framework/templates/api/LegacyConsole.terls.in" >scripts/Console.terls; \
	mkdir -p db/migrations; cp "$$data/"*job_probe.sql db/migrations/; cp "$$data/QueueWorker.terls" scripts/; \
	sha256sum src/legacy/*.terl scripts/QueueWorker.terls db/migrations/*.sql terlan.lock >"$$fixture/before"; \
	"$$cli" migrate; test "$$("$$cli" queue work --once)" = 'delivered 1'; \
	"$$cli" upgrade; sha256sum -c "$$fixture/before"; \
	./turlo config check --database | grep -Fx 'Configuration valid. PostgreSQL reachable.'; \
	cp "$$data/"*delivery_v2.sql db/migrations/; ./turlo migrate; \
	test "$$(./turlo queue work --once)" = 'delivered 1'; \
	test "$$(./turlo queue work --once)" = 'delivered 0'; \
	docker exec "$$TURLO_DB_FIXTURE" psql -v ON_ERROR_STOP=1 -U postgres -d tasks -Atc \
		'SELECT count(*),count(DISTINCT generation) FROM delivery_jobs WHERE delivered' | grep -Fx '2|2'; \
	echo 'Legacy upgrade, both migrations, worker restart and replay passed'

# Keep URL overrides inside this probe so subsequent checks use the fixture database.
define sql_sessions_fixture
( export TURLO_SESSION_URL="$$TERLAN_DATABASE_URL"; \
vm=$$(dirname "$(TERLAN_COMPILER)")/terlan-vm; \
env -u TERLAN_DATABASE_URL -u DATABASE_URL "$(COMPILER)" run scripts/VerifySqlSessions.terls --out-dir _build/sql-sessions; \
image=$$(find _build/sql-sessions/vm -name '*VerifySqlSessions.tvm' -print -quit); \
export TERLAN_DATABASE_URL="$${TURLO_SESSION_URL%/tasks}/postgres"; export DATABASE_URL="$$TERLAN_DATABASE_URL"; \
"$$vm" run "$$image" --script-eval; \
for probe in expired foreign; do \
	log="_build/sql-sessions/$$probe.log"; \
	if "$$vm" run "$$image" --script-eval -- "$$probe" 2>"$$log"; then exit 1; fi; \
	diagnostic=resource.stale_handle; if [ "$$probe" = foreign ]; then diagnostic=resource.owner; fi; \
	grep -F "error[$$diagnostic]" "$$log" || { cat "$$log"; exit 1; }; \
done; )
endef

# Stop a worker between a committed named step and the next open transaction.
define journal_fixture
./turlo migrate snapshot; ./turlo model generate; \
vm=$$(dirname "$(TERLAN_COMPILER)")/terlan-vm; \
export TURLO_LEDGER_URL="$$TERLAN_DATABASE_URL"; \
"$$TERLC" run scripts/Workflows.terls --out-dir _build/journal -- setup; \
image=$$(find _build/journal/vm -name '*Workflows.tvm' -print -quit); \
env -u TERLAN_DATABASE_URL -u DATABASE_URL "$$vm" run "$$image" --script-eval -- unset; \
docker exec "$$TURLO_DB_FIXTURE" createdb -U postgres unrelated; \
other_url="$${TURLO_LEDGER_URL%/*}/unrelated"; \
TERLAN_DATABASE_URL="$$other_url" DATABASE_URL="$$other_url" "$$vm" run "$$image" --script-eval -- different; \
export TURLO_WORKER_READY="$$root/ready"; \
"$$vm" run "$$image" --script-eval -- pause 2>"$$root/worker.err" & pid=$$!; \
attempt=0; until [ -s "$$TURLO_WORKER_READY" ]; do \
    kill -0 "$$pid" || { cat "$$root/worker.err"; wait "$$pid"; exit 1; }; \
    attempt=$$((attempt + 1)); [ "$$attempt" -lt 400 ] || { kill -TERM "$$pid"; wait "$$pid" || true; exit 1; }; sleep 0.05; \
done; \
"$$vm" run "$$image" --script-eval -- locks || { kill -TERM "$$pid" || true; wait "$$pid" || true; exit 1; }; \
kill -TERM "$$pid"; if wait "$$pid"; then exit 1; fi; \
grep -q 'stopped shard .* after signal 15' "$$root/worker.err" || { cat "$$root/worker.err"; exit 1; }; \
[ "$$(cat "$$TURLO_WORKER_READY")" = send ]; \
"$$vm" run "$$image" --script-eval -- resume
endef

# The owner and contender synchronize inside separate VMs using the fixture directory.
define cache_fixture
vm=$$(dirname "$(TERLAN_COMPILER)")/terlan-vm; \
export TURLO_CACHE_ROOT="$$root"; \
"$$TERLC" run scripts/Cache.terls --out-dir _build/cache -- setup; \
image=_build/cache/vm/scripts_Cache.tvm; \
"$$vm" run "$$image" --script-eval -- owner & owner=$$!; \
status=0; "$$vm" run "$$image" --script-eval -- contender || status=1; \
wait "$$owner" || status=1; test "$$status" = 0
endef

.PHONY: test-features
test-features:
	@set -eu; root=$$(mktemp -d); trap 'rm -rf -- "$$root"' EXIT; \
	"$(COMPILER)" run tests/CheckFeatures.terls --out-dir "$$root"

define features_fixture
vm=$$(dirname "$(TERLAN_COMPILER)")/terlan-vm; \
export TURLO_FEATURE_ROOT="$$root"; \
echo 'turlo-mail = { path = "vendor/turlo/packages/mail" }' >>terlan.toml; \
echo 'turlo-storage = { path = "vendor/turlo/packages/storage" }' >>terlan.toml; \
"$$TERLC" run scripts/FeatureTest.terls --out-dir _build/smoke; \
"$$TERLC" run scripts/Features.terls --out-dir _build/features -- setup; \
image=_build/features/vm/scripts_Features.tvm; \
"$$vm" run "$$image" --script-eval -- first & first=$$!; \
status=0; "$$vm" run "$$image" --script-eval -- second || status=1; \
wait "$$first" || status=1; test "$$status" = 0; \
"$$vm" run "$$image" --script-eval -- verify
endef

# Each pass owns a fresh PostgreSQL database, compiler package cache and application tree.
define release_fixture
$(server_fixture); \
$(installed_cli_fixture); \
framework="$$PWD"; \
modules="$$TURLO_HOME/distribution/modules.list"; mv "$$modules" "$$fixture/modules.list"; \
if "$$cli" new "$$fixture/inventory" >"$$log" 2>&1; then cat "$$log"; exit 1; fi; \
grep -F 'missing release modules.list' "$$log"; test ! -e "$$fixture/inventory"; \
mv "$$fixture/modules.list" "$$modules"; \
echo 'stale module' >"$$TURLO_HOME/src/turlo/auth/Obsolete.terl"; \
"$$cli" new "$$fixture/inventory" --database postgres; cd "$$fixture/inventory"; \
test ! -e vendor/turlo/src/turlo/auth/Obsolete.terl; \
echo 'turlo-notifications = { path = "vendor/turlo/packages/notifications" }' >>terlan.toml; \
cp "$$framework/tests/release/InventoryWorker.terls" scripts/; \
"$$cli" make resource Widget widgets name:text,quantity:int,active:bool; \
"$$cli" make resource Brand brands label:text; \
"$$cli" migrate generate jobs vendor/turlo/scripts/Jobs.terls; \
"$$cli" migrate generate notifications vendor/turlo/scripts/Notifications.terls; \
printf '%s\n' '-- +terlan Up' 'CREATE TABLE stock_notices(delivery_key text PRIMARY KEY, body text NOT NULL);' > db/migrations/20991231235959_inbox.sql; \
"$$cli" migrate; "$$cli" migrate snapshot; "$$cli" model generate; \
export TURLO_PROJECT=demo TURLO_TOKEN_SHA256=$$(printf 'test-resource-token' | sha256sum | cut -d' ' -f1); \
test ! -e frontend; test ! -e package.json; "$$cli" build; \
developer_cli="$$cli"; cli="$$PWD/_build/bin/inventory"; $(serve_generated_app); \
widgets="$$url/projects/demo/widgets"; \
check_stock() { code=$$1; shift; actual=$$(curl --disable --noproxy '*' -sS --max-time 15 -o "$$fixture/body" -w '%{http_code}' -H 'Content-Type: application/json' -H 'Authorization: Bearer test-resource-token' "$$@"); test "$$actual" = "$$code" || { cat "$$fixture/body"; exit 1; }; }; \
check_stock 201 -d '{"code":"w1","name":"Cog","quantity":3,"active":true}' "$$widgets"; \
check_stock 403 "$$url/projects/other/widgets/w1"; \
check_stock 200 -X PATCH -d '{"quantity":4,"revision":1}' "$$widgets/w1"; \
check_stock 200 -X PATCH -d '{"quantity":9,"revision":2}' "$$widgets/w1"; \
check_stock 409 -X PATCH -d '{"quantity":5,"revision":2}' "$$widgets/w1"; \
"$$TERLC" run scripts/InventoryWorker.terls --out-dir _build/first-worker -- prepare; \
kill -TERM "$$pid"; wait "$$pid" || :; pid=; \
sha256sum src/inventory/*.terl scripts/*.terls db/migrations/*.sql db/schema.snapshot.json terlan.toml terlan.lock >"$$fixture/before"; \
"$$developer_cli" upgrade; sha256sum -c "$$fixture/before"; \
test ! -e turlo; test ! -e vendor/turlo/bin; \
"$$TERLC" run scripts/InventoryWorker.terls --out-dir _build/restarted-worker -- recover; \
echo 'Inventory stock edit, delayed delivery, quarantine, upgrade and worker replay passed'
endef

# The installed tool owns the generator kit. Native projects vendor the framework source and browser runtime.
PREFIX ?= $(HOME)/.local
CLI_OUT ?= $(CURDIR)/_build/cli
.PHONY: cli install-cli install
install: install-cli
cli:
	"$(COMPILER)" build cli --out-dir "$(CLI_OUT)"

install-cli: cli
	install -d "$(PREFIX)/bin" "$(PREFIX)/share/turlo"
	tar --exclude=.terlan --exclude=_build -cf - bin browser distribution scripts templates packages src terlan.toml LICENSE | tar -xf - -C "$(PREFIX)/share/turlo"
	find src/turlo -mindepth 2 -type f -name '*.terl' -print | LC_ALL=C sort >"$(PREFIX)/share/turlo/distribution/modules.list"
	install -m 755 "$(CLI_OUT)/bin/turlo" "$(PREFIX)/bin/turlo"

.PHONY: test-browser-generation test-angularts test-compiled-commands
test: test-browser-generation
test-browser-generation:
	@set -eu; $(server_fixture); \
	"$(COMPILER)" run tests/Browser.terls --out-dir "$$fixture/check"

test-compiled-commands test-angularts:
	@set -eu; \
	$(server_fixture); \
	$(installed_cli_fixture); \
	unset TERLAN_DATABASE_URL DATABASE_URL TURLO_PROJECT TURLO_TOKEN_SHA256; \
	smoke="$$PWD/tests/AngularTS.mts"; \
	cd "$$fixture"; "$$cli" new shop; cd shop; \
	test ! -e turlo; test ! -e vendor/turlo/bin; test ! -e package.json; test ! -e node_modules; \
	cp terlan.lock "$$fixture/original.lock"; mv .terlan "$$fixture/original-cache"; \
	"$$cli" install; cmp terlan.lock "$$fixture/original.lock"; \
	for schema in Accounts Broadcast Cache Diagnostics Jobs Notifications Scheduler Workflows; do \
		name=$$(printf '%s' "$$schema" | tr A-Z a-z); \
		"$$cli" migrate generate "$$name" "vendor/turlo/scripts/$$schema.terls"; \
	done; \
	"$$cli" migrate validate db/migrations; \
	"$$cli" install; cmp terlan.lock "$$fixture/original.lock"; \
	if "$$cli" route list >"$$log" 2>&1; then exit 1; fi; grep -F 'build the application first' "$$log"; \
	"$$cli" make resource Widget widgets name:text,quantity:int,active:bool; \
	"$$cli" make resource Brand brands name:text,private_note:text; \
	test -z "$$(find ui -name '*.js' -o -name '*.ts')"; \
	sed -i 's/--public code,name,private_note,revision/--public code,name,revision/' db/resources/Brand.model; \
	sed -i 's/API connected/Shop connected/' ui/Workspace.terl; \
	cat web.toml >> terlan.toml; \
	"$$cli" build; test -x _build/bin/shop; test ! -e node_modules; \
	if "$$cli" config check >"$$log" 2>&1; then exit 1; fi; grep -F 'Set TURLO_PROJECT' "$$log"; \
	if TURLO_PROJECT=demo TURLO_TOKEN_SHA256=invalid-credential "$$cli" config check >"$$log" 2>&1; then exit 1; fi; \
	grep -Fq 'Set TURLO_TOKEN_SHA256' "$$log"; if grep -Fq 'invalid-credential' "$$log"; then exit 1; fi; \
	grep -Fq 'Widget' _build/turlo-ui/catalog.json; \
	! grep -q 'private_note' _build/turlo-ui/catalog.json || exit 1; \
	"$$cli" command >"$$fixture/commands"; "$$cli" route list --json >"$$fixture/routes"; \
	"$$cli" openapi export >"$$fixture/openapi"; \
	grep -Fx 'config:check' "$$fixture/commands"; grep -Fq '/health' "$$fixture/routes"; grep -Fq '/health' "$$fixture/openapi"; \
	app="$$PWD/_build/bin/shop"; mkdir "$$fixture/runtime"; cd "$$fixture/runtime"; \
	standalone() { env -i HOME="$$PWD" TMPDIR="$$fixture" PATH="$$PWD" "$$app" "$$@"; }; \
	standalone list >commands; cmp commands "$$fixture/commands"; \
	standalone route:list --json >routes; cmp routes "$$fixture/routes"; \
	standalone openapi:export >openapi; cmp openapi "$$fixture/openapi"; \
	env -i HOME="$$PWD" TMPDIR="$$fixture" PATH="$$PWD" "$$app" serve --host 127.0.0.1 --port 0 >"$$log" 2>&1 & pid=$$!; \
	attempt=0; until url=$$(sed -n 's|^terlc serve: \(http://127\.0\.0\.1:[0-9][0-9]*\)$$|\1|p' "$$log") && [ -n "$$url" ]; do \
		attempt=$$((attempt + 1)); if ! kill -0 "$$pid" 2>/dev/null || [ "$$attempt" -ge 300 ]; then cat "$$log"; exit 1; fi; sleep .1; \
	done; \
	curl --noproxy '*' -fsS --max-time 10 "$$url/health" | grep -Fx '{"status":"ok"}'; \
	curl --noproxy '*' -fsS --max-time 10 "$$url/" >index.html; grep -Fq 'ng-controller="Workspace as vm"' index.html; \
	echo 'Installed CLI, offline restore, standalone commands and AngularTS assets passed'; \
	if [ "$@" = test-angularts ]; then node "$$smoke" "$$url"; fi

.PHONY: test-endpoints test-live-product
test: test-endpoints
test-endpoints test-live-product:
	@set -eu; \
	$(server_fixture); \
	export TERLC="$(COMPILER)" TURLO_ENDPOINT_SECONDS=$(if $(filter test-live-product,$@),60,5) TERLAN_SERVE_RUNTIME_STATE_ROOT="$$fixture"; \
	smoke="$$PWD/tests/LiveProduct.mts"; \
	cli="$$PWD/bin/turlo"; mkdir -p "$$fixture/examples/live"; \
	cp -R browser "$$fixture/"; \
	cp -R examples/live/src examples/live/views examples/live/assets examples/live/scripts "$$fixture/examples/live/"; \
	if [ -d "$$fixture/examples/live/src/live/turlo_views" ]; then rm -r -- "$$fixture/examples/live/src/live/turlo_views"; fi; \
	sed 's|path = "../.."|path = "'"$$PWD"'"|' examples/live/terlan.toml > "$$fixture/examples/live/terlan.toml"; \
	cd "$$fixture/examples/live"; $(serve_generated_app); \
	if [ "$@" = test-live-product ]; then node "$$smoke" "$$url"; exit; fi; \
	"$$TERLC" run scripts/Check.terls --out-dir "$$fixture/check" -- "$$url"

.PHONY: test-child-inputs
test: test-child-inputs
test-child-inputs:
	@set -eu; $(server_fixture); \
	framework="$$PWD"; cp -r tests/children "$$fixture/library"; \
	sed -i "s|path = \"../..\"|path = \"$$framework\"|" "$$fixture/library/terlan.toml"; \
	cd "$$fixture/library"; cli="$$framework/bin/turlo"; \
	export TERLC="$(COMPILER)" TERLAN_SERVE_RUNTIME_STATE_ROOT="$$fixture"; \
	$(serve_generated_app); \
	"$$TERLC" run Check.terls -- "$$url"

.PHONY: test-view-generation
test: test-view-generation
test-view-generation:
	@set -eu; $(server_fixture); \
	TERLC="$(TERLAN_COMPILER)" "$(COMPILER)" run tests/Views.terls --out-dir "$$fixture/check"

.PHONY: test-live-model
test: test-live-model
test-live-model:
	node tests/LiveModel.mts

.PHONY: test-package-web
test: test-package-web
test-package-web:
	@set -eu; \
	exec </dev/null; \
	$(server_fixture); \
	cd examples/providers; \
	"$(COMPILER)" build .; \
	for mode in default custom; do \
		unset TURLO_EDITION; if [ "$$mode" = custom ]; then export TURLO_EDITION='<nightly>'; fi; \
		log="$$fixture/$$mode.log"; \
		TERLAN_SERVE_RUNTIME_STATE_ROOT="$$fixture/$$mode" TERLAN_SERVE_TRUSTED_HOST_CAPABILITIES=1 TERLAN_SERVE_RUNTIME_ONLY=1 \
			"$(COMPILER)" serve _build/.terlan/application/web --host 127.0.0.1 --port 0 >"$$log" 2>&1 & pid=$$!; \
		until url=$$(sed -n 's|^terlc serve: \(http://127\.0\.0\.1:[0-9][0-9]*\)$$|\1|p' "$$log") && [ -n "$$url" ]; do \
			kill -0 "$$pid" 2>/dev/null || { cat "$$log"; exit 1; }; sleep .1; \
		done; \
		"$(COMPILER)" run scripts/CheckWeb.terls --out-dir "$$fixture/check" -- "$$url" "$$mode" || { cat "$$log"; exit 1; }; \
		kill -TERM "$$pid"; wait "$$pid"; pid=; \
	done

.PHONY: test-package-files
test-package-web: test-package-files
test-package-files:
	@set -eu; \
	exec </dev/null; \
	$(server_fixture); \
	cp -R tests/package-files "$$fixture/gallery"; \
	sed -i "s|path = \"../..\"|path = \"$$PWD\"|" "$$fixture/gallery/terlan.toml"; \
	cd "$$fixture/gallery"; "$(COMPILER)" build .; \
	web=_build/.terlan/application/web; mkdir -p "$$web/art"; \
	printf '\211PNG\r\n\032\n\000\377' >"$$web/art/icon.png"; \
	TERLAN_SERVE_RUNTIME_STATE_ROOT="$$fixture/state" TERLAN_SERVE_RUNTIME_ONLY=1 \
		"$(COMPILER)" serve "$$web" --host 127.0.0.1 --port 0 >"$$log" 2>&1 & pid=$$!; \
	until url=$$(sed -n 's|^terlc serve: \(http://127\.0\.0\.1:[0-9][0-9]*\)$$|\1|p' "$$log") && [ -n "$$url" ]; do \
		kill -0 "$$pid" 2>/dev/null || { cat "$$log"; exit 1; }; sleep .1; \
	done; \
	curl -fsS --max-time 10 -D "$$fixture/headers" "$$url/vendor/gallery/images/icon.png" >"$$fixture/download" || { cat "$$log"; exit 1; }; \
	grep -iq '^content-type: image/png' "$$fixture/headers"; \
	cmp "$$web/art/icon.png" "$$fixture/download"; \
	echo 'Package file content type and binary bytes passed'

# Default to inventory's lock. Test a published ref or a working copy in isolation.
.PHONY: test-report-diagnostics test-postgres-consumer-db test-postgres-types-db test-postgres-sessions-db
test-report-diagnostics test-postgres-consumer-db test-postgres-types-db test-postgres-sessions-db: export POSTGRES_REF ?=
test-report-diagnostics test-postgres-consumer-db test-postgres-types-db test-postgres-sessions-db: export POSTGRES_SOURCE ?=

# Each consumer resolves its selected verifier into an isolated cache and manifest.
define inventory_postgres_package
	export TERLAN_PACKAGE_CACHE_DIR="$$app/.terlan/packages"; \
	url=https://github.com/terlan-lang/terlan-postgres.git; \
	if [ -n "$$POSTGRES_REF" ]; then \
		[ -z "$$POSTGRES_SOURCE" ] || { echo 'Choose POSTGRES_REF or POSTGRES_SOURCE' >&2; exit 2; }; \
		repo="$$root/postgres"; git init -q "$$repo"; \
		git -C "$$repo" remote add origin "$$url"; \
		GIT_TERMINAL_PROMPT=0 git -C "$$repo" fetch -q --no-tags origin -- "$$POSTGRES_REF"; \
		rev=$$(git -C "$$repo" rev-parse 'FETCH_HEAD^{commit}'); \
		git -C "$$repo" update-ref HEAD "$$rev"; \
		echo "Testing published terlan-postgres $$rev"; \
		git -C "$$repo" cat-file -e "$$rev:sql-verifier-v1.wasm" || { echo 'Published revision lacks the SQL verifier' >&2; exit 1; }; \
	elif [ -n "$$POSTGRES_SOURCE" ]; then \
		repo="$$root/postgres"; git init -q "$$repo"; \
		cp -R "$$POSTGRES_SOURCE/terlan.toml" "$$POSTGRES_SOURCE/src" "$$POSTGRES_SOURCE/sql-verifier-v1.wasm" "$$repo/"; \
		git -C "$$repo" remote add origin "$$url"; git -C "$$repo" add .; \
		git -C "$$repo" -c user.name=Turlo -c user.email=test@example.invalid commit -qm fixture; \
		rev=$$(git -C "$$repo" rev-parse HEAD); \
	else \
		repo=distribution/terlan-postgres.bundle; cp examples/inventory/terlan.lock "$$app/"; \
		rev=$$(sed -n 's/^rev = "\([0-9a-f]*\)"$$/\1/p' "$$app/terlan.lock"); \
	fi; \
	bin/seed-package "$$repo" "$$url" "$$rev" "$$TERLAN_PACKAGE_CACHE_DIR"
endef

test-postgres-types-db: migration-tool
	@$(start_postgres_fixture); ( \
		root=$$(mktemp -d); trap 'rm -r -- "$$root"' EXIT; \
		app="$$root/inventory"; mkdir -p "$$app/src/inventory" "$$app/scripts" "$$app/db/migrations"; \
		$(inventory_postgres_package); \
		sed -e '/^turlo =/d' -e "s/rev = \"[0-9a-f]*\"/rev = \"$$rev\"/" examples/inventory/terlan.toml > "$$app/terlan.toml"; \
		cp examples/inventory/scripts/Migrate.terls tests/postgres-types/*.terls "$$app/scripts/"; \
		cp tests/postgres-types/*.sql "$$app/db/migrations/"; \
		cp tests/postgres-types/Reports.terl "$$root/"; \
		export TERLC="$(COMPILER)" TERLAN_MIGRATIONS="$${TERLAN_MIGRATIONS:-terlan-migrations}"; \
		cd "$$app"; "$(COMPILER)" package fetch .; \
		"$(COMPILER)" run scripts/Migrate.terls -- apply db/migrations; \
		"$(COMPILER)" run scripts/Migrate.terls -- snapshot db/migrations db/schema.snapshot.json false; \
		"$(COMPILER)" run scripts/Migrate.terls -- snapshot db/migrations db/schema.snapshot.json true; \
		docker exec "$$db" psql -v ON_ERROR_STOP=1 -U postgres -d tasks -c 'DROP CAST (phase AS bigint)'; \
		if "$(COMPILER)" run scripts/Migrate.terls -- snapshot db/migrations db/schema.snapshot.json true >"$$root/drift.log" 2>&1; then \
			echo 'Snapshot check missed a removed PostgreSQL cast' >&2; exit 1; \
		fi; \
		grep -F 'db.schema.dirty' "$$root/drift.log" || { cat "$$root/drift.log"; exit 1; }; \
		sed -n '/^CREATE CAST /p' db/migrations/*.sql | docker exec -i "$$db" psql -v ON_ERROR_STOP=1 -U postgres -d tasks; \
		"$(COMPILER)" run scripts/Migrate.terls -- snapshot db/migrations db/schema.snapshot.json true; \
		cp "$$root/Reports.terl" src/inventory/; \
		"$(COMPILER)" run scripts/Verify.terls; \
		"$(COMPILER)" run scripts/Diagnostics.terls; \
	)

test-postgres-consumer-db test-postgres-sessions-db: migration-tool
	@$(start_postgres_fixture); ( \
		root=$$(mktemp -d); trap 'rm -r -- "$$root"' EXIT; \
		framework="$$PWD"; bin/snapshot "$$PWD" "$$root"; \
		app="$$root/vendor/turlo/examples/inventory"; mkdir -p "$$app"; \
		$(inventory_postgres_package); \
		cp -R examples/inventory/db examples/inventory/src examples/inventory/scripts examples/inventory/tests "$$app/"; \
		sed "s/rev = \"[0-9a-f]*\"/rev = \"$$rev\"/" examples/inventory/terlan.toml > "$$app/terlan.toml"; \
		export TERLC="$(COMPILER)"; cd "$$app"; "$(COMPILER)" package fetch .; \
		../../bin/turlo migrate; ../../bin/turlo migrate snapshot --check; \
		docker exec -i "$$db" psql -v ON_ERROR_STOP=1 -U postgres -d tasks < tests/fixture.sql; \
		if [ "$@" = test-postgres-sessions-db ]; then \
			grep -Fx "rev = \"$$rev\"" terlan.lock; \
			$(sql_sessions_fixture); \
			"$(COMPILER)" run scripts/VerifyNestedLocks.terls --out-dir _build/nested-locks; \
			cd "$$framework"; \
			bin/turlo new "$$root/orders" --database postgres --checkout "$$TERLAN_PACKAGE_CACHE_DIR/git/$$rev" --rev "$$rev"; \
			grep -Fx "rev = \"$$rev\"" "$$root/orders/terlan.lock"; \
			cp tests/Workflows.terls "$$root/orders/scripts/"; cd "$$root/orders"; \
			docker exec "$$db" createdb -U postgres ledger; \
			export TERLAN_DATABASE_URL="$${TERLAN_DATABASE_URL%/tasks}/ledger"; \
			./turlo make resource Receipt receipts operation:text; \
			./turlo migrate generate workflows vendor/turlo/scripts/Workflows.terls; ./turlo migrate; \
			$(journal_fixture); exit 0; \
		fi; \
		docker exec "$$db" createdb -U postgres -T tasks reports; \
		export TURLO_REPORTS_URL="postgres://postgres:$$password@127.0.0.1:$$port/reports"; \
		for probe in NestedLocks CteWrites Conflict Reports TupleRows SharedRows Returning Transactions Connections ScopedReports Calculations FunctionSignatures Operators ScalarSelections Expressions; do \
			"$(COMPILER)" run "scripts/Verify$$probe.terls" --out-dir "_build/verify-$$probe"; \
			rm -r -- "_build/verify-$$probe"; \
		done; \
	)

test-report-diagnostics:
	@set -eu; root=$$(mktemp -d); trap 'rm -r -- "$$root"' EXIT; \
		app="$$root/inventory"; mkdir -p "$$app/src/inventory" "$$app/db"; \
		$(inventory_postgres_package); \
		sed -e '/^turlo =/d' -e "s/rev = \"[0-9a-f]*\"/rev = \"$$rev\"/" examples/inventory/terlan.toml > "$$app/terlan.toml"; \
		cp examples/inventory/db/schema.snapshot.json "$$app/db/"; \
		sed -n '/^module /p; /^import std/p; /^pub struct StockTotal/p; /^pub stock(/,$$p' examples/inventory/src/inventory/Reports.terl > "$$app/src/inventory/Reports.terl"; \
		cp "$$app/src/inventory/Reports.terl" "$$root/Reports.terl.txt"; \
		"$(COMPILER)" package fetch "$$app"; \
		{ echo "module inventory.Reports."; sed -n '/^import std.collections/p; /^import std.core.{/p; /^verify()/q; /^struct Balance/,$$p' examples/inventory/scripts/VerifyConflict.terls; } > "$$root/Conflict.terl.txt"; \
		{ echo "module inventory.Reports."; sed -n '/^import std.collections/p; /^import std.core.{/p; /^verify()/q; /^struct Stock/,$$p' examples/inventory/scripts/VerifyCteWrites.terls; } > "$$root/CteWrites.terl.txt"; \
		cp examples/inventory/src/inventory/Availability.terl "$$root/Availability.terl.txt"; \
		cp examples/inventory/src/inventory/StockMargin.terl "$$root/StockMargin.terl.txt"; \
		cp examples/inventory/src/inventory/StockBatches.terl "$$root/StockBatches.terl.txt"; \
		cp examples/inventory/src/inventory/StockFlags.terl "$$root/StockFlags.terl.txt"; \
		cp examples/inventory/src/inventory/StockLabels.terl "$$root/StockLabels.terl.txt"; \
		cp examples/inventory/src/inventory/StockPrefixes.terl "$$root/StockPrefixes.terl.txt"; \
		cp examples/inventory/src/inventory/StockSlices.terl "$$root/StockSlices.terl.txt"; \
		cp examples/inventory/src/inventory/StockPacking.terl "$$root/StockPacking.terl.txt"; \
		cp examples/inventory/src/inventory/ProfileDocuments.terl "$$root/ProfileDocuments.terl.txt"; \
		cp examples/inventory/src/inventory/StockLocations.terl "$$root/StockLocations.terl.txt"; \
		cp examples/inventory/src/inventory/CatalogCoverage.terl "$$root/CatalogCoverage.terl.txt"; \
		cp examples/inventory/src/inventory/StockRollup.terl "$$root/StockRollup.terl.txt"; \
		cp examples/inventory/src/inventory/BackupNetwork.terl "$$root/BackupNetwork.terl.txt"; \
		cp examples/inventory/src/inventory/StockLeaders.terl "$$root/StockLeaders.terl.txt"; \
		cp examples/inventory/src/inventory/CatalogGaps.terl "$$root/CatalogGaps.terl.txt"; \
		cp tests/ReportDiagnostics.terls "$$root/"; cd "$$root"; "$(COMPILER)" run ReportDiagnostics.terls --out-dir check -- "$$app"
