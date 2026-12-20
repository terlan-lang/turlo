[Documentation](REFERENCE.md) / Views and live interfaces

# Templates and assets

## Render a typed Terlan HTML view

Place a [`.terl.html` page](../examples/middleware/src/middleware/greeting.terl.html)
beside its [handler](../examples/middleware/src/middleware/Views.terl).
Declare the page and its [layout](../examples/middleware/src/middleware/page-layout.terl.html)
in the handler module. Terlan checks both sets of inputs and escapes text
and HTML attributes during rendering.

```terlan
import std.http.Response.
import std.template.Template.

template PageLayout from "./page-layout.terl.html" {
    title: String,
    description: String,
}.

template Greeting from "./greeting.terl.html" {
    title: String,
    name: String,
}.

page(name: String): Template.Html ->
    Greeting(title = "Welcome", name = name).

welcome(name: String): Response -> Response.html(page(name)).
```

In `greeting.terl.html`, use the layout as a Terlan component.

```html
<page-layout title={title} description={name}>
  <h1>{title}</h1>
  <p>{name}</p>
</page-layout>
```

The layout places `{children}` inside `<main>` and uses the typed inputs
for its title and description. Use `String` for caller-supplied values
such as `{name}`. Reserve `Template.Html` for trusted fragments. Run
`make test-views` to check the HTML content type, metadata and escaped
output through the router. The [signed report](../tests/links/src/links/Http.terl)
uses the same API for a [small fragment](../tests/links/src/links/report.terl.html)
whose input comes from a route capture. Keep the explicit `Template.Html`
return type on the helper until the native compiler can select the
`Response.html` overload directly from a template call.

The static browser entry pages
below remain inputs to the frontend build.

## Choose JavaScript and CSS independently

`turlo new` creates an API with no npm dependencies. Frontend libraries
belong to the application. The [web examples](../templates/web) use Terlan's
asset pipeline so `turlo build` packages the page and API together.

For a fresh project, run these commands from the workspace. They copy
a React page that calls the application's `/health` endpoint.

```sh
export PATH="$PWD/turlo/bin:$PWD/terlan/target/debug:$PATH"
web="$PWD/turlo/templates/web"
turlo new shop --database postgres --checkout ./terlan-postgres
cd shop
mkdir assets frontend
cp "$web/index.html" assets/
cp "$web/react.js" assets/index.js
cp "$web/health.js" "$web/app.css" "$web/main.jsx" frontend/
cat "$web/bootstrap.toml" >> terlan.toml
printf 'node_modules/\n' >> .gitignore
npm install --save-exact react react-dom bootstrap
turlo build
_build/bin/shop serve
```

Open the printed URL. Commit the npm manifest and lockfile, then run
`npm ci` after a fresh checkout. Use the same entry point for other
JavaScript imports. For plain JavaScript, copy `index.js` in place of
`react.js`, skip `main.jsx` and omit the React packages. For local CSS
alone, use `plain.toml` in place of `bootstrap.toml` and omit Bootstrap.
Plain JavaScript with local CSS needs no application npm packages.

To add Bootstrap to an existing web project, install it with npm and
edit the existing section in `terlan.toml`. Stylesheet paths start at
the project root. Put vendor CSS first so equally specific local rules
take precedence.

```toml
[web.assets]
directory = "assets"
styles = ["node_modules/bootstrap/dist/css/bootstrap.min.css", "frontend/app.css"]
```

Import any desired Bootstrap JavaScript plugins in `assets/index.js`.
Rebuild after changing assets. Run `make test-web` in Turlo with Node 24,
npm and Playwright installed. Set `NODE_PATH` to the directory containing
Playwright and optionally set `CHROMIUM` to a browser executable.

---

Previous · [Email verification and password reset](recovery.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [AngularTS screens](angularts.md)
