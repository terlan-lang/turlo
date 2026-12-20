[Documentation](REFERENCE.md) / Views and live interfaces

# AngularTS screens

## Use the generated AngularTS screens

Both the installed CLI and the project generator supply `ui/index.html`,
[`ui/Workspace.terl`](../templates/api/Workspace.terl.in) and a `web.toml` manifest fragment. Enable the browser build
once in a fresh project. Merge the settings manually if you already have
a web assets section.

```sh
cat web.toml >> terlan.toml
turlo build
```

Turlo ships the [AngularTS runtime](../browser/README.md) and its MIT license
under `vendor/turlo/browser/`. No application npm install, package manifest
or handwritten JavaScript is needed. Server-only builds can leave the
fragment separate.

Edit `ui/Workspace.terl` to change the health message, resource routes or
when to accept a response. For example, the status component calls

```terlan
pub health(status: String): String ->
    if { status == "ok" -> "Shop connected"; _ -> "Shop unavailable" }.
```

With the fragment enabled, `turlo check` and `turlo build`
compile this module with `terlc emit-js`. The [catalog generator](../scripts/Catalog.terls)
reads the `--public` list from each `db/resources/*.model`. Every listed
field must be selected, unique and distinct from the scope key. Keep
private columns out of this list. Changing the projection updates the
screen on the next build. The [AngularTS adapter](../browser/workspace.js)
registers the shared catalog, router and components. Terlan bundles the
result from `_build/turlo-ui`. Use Turlo to regenerate these disposable
assets after changing the application.

Complete the resource migration,
snapshot and model generation before loading records. Specify the project
and its bearer token in the running page. The token stays in component
memory. AngularTS requires HTTPS for bearer requests, including local development.

Run `make test-browser-generation` for the projection and compiler checks.
Run `make test-angularts` with Playwright on NODE_PATH for the browser flow.
This also runs the installed CLI checks, including generation and validation
of all eight framework migrations and an offline restore after generation.
Existing applications with a custom `ui/index.js` keep their current entry
and resource modules.

---

Previous · [Templates and assets](templates.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Live events and endpoint functions](endpoints.md)
