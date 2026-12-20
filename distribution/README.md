# PostgreSQL release mirror

`terlan-postgres.rev` selects the default commit for Turlo's PostgreSQL
starter. The Git bundle contains that commit and its ancestors, including
the older tasks example pin. The default revision contains the driver,
migration adapter and SQL verifier. The canonical origin remains
`https://github.com/terlan-lang/terlan-postgres.git`. The release mirror
also works before the corresponding commits have reached that origin.
It contains only committed Git objects. The PostgreSQL project's [Apache 2.0 license](terlan-postgres.LICENSE)
is available in the restored package under `.terlan/packages/git/<rev>/LICENSE`.
