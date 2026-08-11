# Releasing install-util

Several projects vendor this repository as a submodule. A release is the only
thing they can point at and reason about, so a release has to be a name, not a
commit id.

## The policy

**Trunk only.** `master` is the only integration branch. Work happens on a
short-lived branch and is merged; no fix lands on a release branch that has not
landed on `master` first.

**Tag every commit on `master`.** A commit on `master` is a release the moment a
consumer can fetch it.

**MAJOR when a consumer must do something.** Not when the diff is large:

| bump | meaning for a consumer |
|---|---|
| MAJOR | Something must be done before or during the bump — a schema change, a renamed variable, a changed return value. Read `docs/UPGRADING.md` and act. |
| MINOR | New capability, nothing to do. Existing scripts render identically. |
| PATCH | Fix, nothing to do. |

`08868da` is the reference case for MAJOR. It changed `_cfg_get_ssh` from
returning `server.ssh` to returning `server.name`, so every project where those
two differ silently contacts a different host after the bump. It shipped as an
untagged commit in the middle of a 40-commit run without a release. A tag would
not have made the change safe, but it would have made it visible and refusable.

The annotated tag message is the release note. Say what changed and what a
consumer has to do:

    git tag -a v6.0.0 -m 'server.kind is required; see docs/UPGRADING.md'
    git push origin master v6.0.0

## What a consumer is pinned to

The submodule pin is the version, and it is the only declaration of it. Read it
with:

    git -C install-util describe --tags
