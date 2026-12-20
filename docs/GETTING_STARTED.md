# Getting started with Turlo

Use the Terlan 0.0.11 development tools with the matching standard library, web toolchain and PostgreSQL-enabled runtime. The [installation guide](installation.md#compiled-commands) covers building from source. You will also need Git, Make and a POSIX shell.

```sh
git clone https://github.com/terlan-lang/turlo.git
cd turlo
make install
export PATH="$HOME/.local/bin:$PATH"
cd ..
turlo new inventory
cd inventory
turlo build
_build/bin/inventory serve --host 127.0.0.1 --port 8080
```

Open [the health endpoint](http://127.0.0.1:8080/health). The starter responds with `{"status":"ok"}` before you configure a database.

The installed `turlo` command creates projects, generates code and builds releases. Each compiled application includes its own commands. Run `_build/bin/inventory list` to see them.

Next, [generate a PostgreSQL resource](resources.md#scaffold-a-postgresql-resource) or [build a live product card](../examples/live/README.md).

For deployment, see the [release guide](installation.md#deploy-the-http-application-and-workers) and the [current browser session limits](live.md#running-live-pages-on-multiple-replicas).
