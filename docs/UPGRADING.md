# Upgrading a project to a newer install-util

This framework is vendored by six projects, each with its own database. Those
databases have diverged, and there is deliberately **no migration runner**:
reconciling them is a judgement call, made per project by a person reading the
diff. `sql/upgrade-vN.sql` is reference SQL you read, adapt and apply.

## The ownership rule

**The framework owns exactly the columns the framework's own code reads.** That
is falsifiable — grep `rc.sh` and `utils/`. Everything else belongs to the
project, and framework SQL only ever adds.

| Owner | Objects |
|---|---|
| framework | the key columns of `app`, `env`, `server`, `deployment`; `deployment.sudo`; `server.kind`/`role`/`host_name`; `meta` |
| project | `deployment.version`, `deployment.publish_port`, `app.internal_port`, `app.ordinal`, `app.description`, `app.is_auto_install`, `env.services_env`, `app.ip_suffix`, `env.ip_prefix`, `vw_app`, every `vm*` table, and all project views |

Dropping anything is a project decision, made in that project. If framework SQL
ever needs to drop or rebuild, that is a bug in the framework SQL.

## The four-step gate

Do these on a branch, in order. The first three change nothing you cannot throw
away with a `git checkout`.

**1. Bump.** Point the submodule at the new tag and record the floor:

    git -C install-util fetch origin && git -C install-util checkout <tag>
    echo '>=<tag>' > install-util.version

Rollback: `git checkout -- install-util`. No state has been touched.

**2. Apply the SQL by hand.** Read `install-util/sql/upgrade-vN.sql`, drop the
statements your database already satisfies, and apply the rest through the
framework so the dump is regenerated correctly:

    export ROOT="$PWD"; source install-util/rc.sh
    _query <<'SQL'
    BEGIN TRANSACTION;
    ...
    COMMIT;
    SQL

`_sqlite_query` only writes back to `config.db.sql` when the SQL ends in
`COMMIT`, and runs with `-bail`, so a failed statement writes nothing at all.
This step is atomic. Then read `git diff config.db.sql` before committing and
confirm only the intended additions appear.

Rollback: `git checkout config.db.sql`.

**3. Render-diff. This is the real gate.** Before step 1, capture
`DEBUG=3 ./install.sh <env> <app>` for every deployment and keep the rendered
`apps/*/artifacts/<env>/*.sh` somewhere outside the repo. After step 2, capture
again and diff the two trees.

**Byte-identical rendered artifacts prove the change is behaviour-preserving**,
which no schema assertion can. Investigate every difference before executing
anything. `DEBUG=3` neither executes nor rsyncs.

Rollback: nothing has run; discard the branch.

**4. Execute.** One low-risk app first, then the rest. Rollback is checking out
the pre-bump branch and re-running `install` — app scripts are `docker rm -f`
plus `docker run` against named volumes, so they are idempotent.

## The `server.ssh` retirement

This is the actual reason some projects are stuck below v3.

Up to v2.8, `_cfg_get_ssh` returned `server.ssh`. Commit `08868da`
(*"only use ssh alias (server name) from now on"*) made `server.name` the alias
and left `ssh` legacy. Any project where `ssh <> name` therefore contacts a
**different host** after upgrading past that commit, silently.

Reconcile before bumping: for each server, decide whether `name` or `ssh` is the
real alias, make `server.name` that value, and add a matching `Host` block in
`ssh/config`. A project is conformant when `name == ssh` on every row; check
with `SELECT name, ssh FROM server WHERE ssh IS NOT NULL AND ssh <> name`.

`ssh_verify` was the last place in the framework still reading `server.ssh`; it
now reads `name` like everything else, so the column is unused by framework code
and each project can drop it when it reconciles.
