# Install Utility

This repository provides a bash/ssh-based utility for practically scaffolding
a provisioning and/or deployment configuration.

Releases are tags on `master`; see `docs/RELEASING.md` for the tagging policy
and `docs/UPGRADING.md` for moving a project onto a newer one.

## Where this repo lives

The canonical remote is private. `master` is protected, merges are rebase-only,
and every change lands through a reviewed pull request.

Nothing is mirrored to a public remote. Keep it that way: this repository is
shared by every estate that vendors it, so it must never carry a customer name,
hostname, address or version.

## Setting up
### Interactive shell

You can execute `shell.sh` to run an interactive shell. This will assume
the `ROOT` variable will point to your project's root. Create a file
`shell.sh` as such:

```
#!/bin/bash

ROOT="$(cd "$(dirname "$BASH_SOURCE[0]")" && pwd)"
env ROOT=$ROOT $ROOT/install-util/shell.sh
```

And invoke it from your command line:

```
./shell.sh
```

### Command-line script

To use any of the util functions (such as `install`), you would include
the rc.sh and declare the ENV variable in a script called `install.sh`:
```
#!/bin/bash

set -eu

ROOT="$(cd "$(dirname "$BASH_SOURCE[0]")" && pwd)"
ENV="$1"
shift
source $ROOT/install-util/rc.sh

install $@
```

Calling the script from the shell with arguments will try to install one or
more applications directly:

```
./install.sh testing mysql redis
```

### `config.db.sql`
The config.db.sql file contains an sqlite3 database that is used to store
any information related to the project. By default, it should be initialized
with the files from 'sql/', starting with schema.sql and any additional
upgrade files.

It's practical to have a script in place to open an sqlite shell to edit the
database's contents, but if you're somewhat familiar with SQL you could simply
edit the file as well.

The scripts utilize a somewhat naive implementation following
"open/query/close", which obviously will lead to race conditions in case of
concurrent access. Simplicity wins the trade-off, here.  As long as the queries
are read-only, this poses no issue, but it's something to be aware of when
doing writes or manually editing the file while also running scripts. 

### `ssh/config`
This is a `ssh_config(5)` file that may contain all servers used in the deployments
configuration. Also, it is advisable to add control socket configuration to this 
file to avoid needless reconnecting during installation/deployment:

```
Host *
  ControlMaster auto
  ControlPath=/tmp/project-%C
  ControlPersist 300
  ServerAliveInterval 10
```

### Project configuration
The `project.sh` file is used to declare global project-specific variables that
can be used in the build script. If the variables are needed in the install
scripts as well, they need to be declared in the `build_vars` variable.

The file may also provide bash functions that can be invoked by the build-script.

At the very least, it should provide a 'NAMESPACE' variable:

```
export NAMESPACE="my-project"
```

### Generic app configuration
The `vars.sh` file is used to declare variables for each app. This is typically
used to read configuration from the config database based on the `$ENV` and 
`$app` variables. This would include information such as docker networking, for
example.

## Apps
The `$ROOT/apps/` directory contains the applications that can be installed on
servers, either as a dependency for other apps or as part of the provisioning.
Refer to each of the README files in their respective app folder for
app-specific documentation.

Generally speaking, installing an app will follow these steps:

1. The file `install.sh` in the `apps/$APPNAME` directory is checked. If it
   doesn't exist, it is considered an invalid app name and the script exits.
2. The servers to deploy to are looked up in the `deployment` table for this app
   and environment. Each matching `node_id` row names its own server, so one app
   may be deployed to several servers within one environment; each is visited in
   turn. If the deployment is not configured, the script exits with an error
   message. A server called "local" runs in the local shell; otherwise the server
   name is the SSH Host alias, as configured in `ssh/config`.

   Three environment variables narrow the selection: `SERVER=<name>` picks one
   server, `NODE_ID=<n>` one node, and `ROLE=<role>` restricts to servers whose
   `server.role` matches.
3. If there is also a build.sh present, an `artifacts` directory is created within
   the app directory, with the selected environment as a subdirectoy. The full path
   to this directory is assigned to the `$artifacts` variable for use in the build.sh
   script.
4. Subsequently, the build script is invoked. Available variables are `$ENV`, `$app`,
   `$resources` (pointing to the app's resources directory, if it exists) and whatever
   variables are exported by the `vars.sh` file. The `build_vars` variable is used
   to indicate to the install script which variables can be propagated to the install
   script. See the 'Variables' section below for the available variables.
5. If there are resources and/or artifacts, an SSH connection to the relevant server
   is opened and files are rsync'd to `~/$app/$ENV/resources` and `~/$app/$ENV/artifacts`
   respectively. The variables `$resources` and `$artifacts` pointing to the remote
   equivalent are updated accordingly. 
6. A env-specific install script is generated by declaring all the vars indicated by
   the `$build_vars` variable, and whatever variables are detected to be exported in
   the build script and used in the install script. Then the `install.sh`
   script is appended.
7. The newly generated env-specific install script is fed to a shell opened on
   the SSH server, or executed by the local shell if the deployment indicates such.

### Variables
The following variables are available to all build and install scripts:

- `$ENV` - The current target environment. This is the app's deployment
  environment, e.g. 'production'.
- `$NAMESPACE` - The project's namespace, useful for prefixing, especially when
  needing to run multiple projects locally. This is declared in project.sh
- `$app` - The name of the app that is currently being installed.
- `$SERVER` - The name of the server currently being deployed to. A deployment
  may span several servers within one environment (one `node_id` row each), so
  a script that needs to know *where* it is running must key on this rather
  than on `$ENV`.
- `$resources` - a full path to the resources directory of the app. In
  `build.sh` this refers to the local directory; in `install.sh` this refers to
  the rsync'd remote. Note that it remains empty if no `build.sh` exists.
- `$artifacts` - a full path to the artifacts directory for the current
  environment of the app. The path handling difference between `build.sh` and
  `install.sh` locally and remotely is the same as for resources.

All variables exported from the `build_vars` variable are expanded too. Note
that this variable can be amended on a per-app per-deployment basis in the
`vars.sh` file.

### Debugging
`DEBUG` holds a set of single-character flags. Run `DEBUG=? ./install.sh` to
print them:

| Flag | Effect |
|------|--------|
| `X`  | trace install-util itself with `bash -x` |
| `x`  | run the generated scripts with `bash -x` |
| `s`  | print every SQL statement |
| `v`  | print the variable declarations baked into each script |
| `i`  | print info messages |
| `p`  | prompt at vital stages (show script, drop to a shell, continue) |
| `O`  | make file operations verbose (rsync, mkdir) |
| `D`  | dry run: rsync with `-n`, and do not execute the generated scripts |

Three numeric shortcuts expand to common combinations:

```
DEBUG=1 ./install.sh testing mysql redis    # ixp
DEBUG=2 ./install.sh testing mysql redis    # ixpvsO
DEBUG=3 ./install.sh testing mysql redis    # ixpvsOXD  -- the dry run
```

`DEBUG=3` is the one to reach for before a real deploy: it prints the command
that would have been executed and leaves the target untouched. Note that
`build.sh` still runs locally, so any secrets it fetches are still written into
the artifacts directory.

### Application-specifics

Some applications may need a VERSION which needs to be installed. An
environment variable is used for this:

```
VERSION="the-version" ./install.sh the-env the-app
```

Typically, a version would correspond to a docker image tag, but this
is up to the application install script itself.

### Shell usage

Running the shell will show a prompt:

```
server-config [NAMESPACE] 
```

The shell is mainly useful for accessing remote servers; the `ssh` command
is wrapped with a function that will use the `ssh/config` file.

Also, the `project.sh` file is included, plus whatever additional utilities
you might have included in the shell. This means that you can add whatever
useful functions you want in the `project.sh` file, and use the shell to
execute them.

For example, in `project.sh':

```
monitor() {
    local env="$1"
    local app="$2"
    local server;

    server="$(_query <<-EOSQL
        SELECT 
            ssh 
        FROM 
            deployment 
                INNER JOIN server on server_name=server.name 
        WHERE 
            app_name='$app' AND env_name='$env'
    )"
    ssh -t $server docker logs --tail=10 --follow $NAMESPACE-$app-$env
}
```

Then, in the shell, run:

```
monitor production webapp
```

and this will connect to the ssh associated with the 'production' deployment
of 'webapp' and tail the logs of the docker container
`NAMESPACE-webapp-production`. Of course, the docker naming convention is
something you'd configure as part of the `vars.sh` file. You could add your
own abstractions to this, as this project aims to avoid imposing any 
convention that is not applicable to your situation.

## Robustness
All scripts are executed within a `set -euo pipefail` bash shell. This means
that any command invoked that results in an error is considered a failing script.

### Error codes
If you would use a subshell command substitution, the error code of that shell
is lost when used directly in a string, or in a `local` declaration. It is
therefore better to always declare variables for such substitutions so the
error codes are interpreted correctly. 

For example:
```
# Don't do this:
local var="$(_my_helper_func "$ENV" "$app")
# But do this:
local var; var="$(_my_helper_func "$ENV" "$app")

# Don't do this:
echo "$(do_something) $(do_something_else)"
# But do this:
var1="$(do_something)"
var2="$(do_something_else)"
echo "$var1 $var2"
```

### Undefined variables
If variables may or may not be available, it is prudent to always provide
a default value. It's best to declare these as early as possible, using `{:-}`
to express default values (if empty or unset, will be overwritten):

```
my_var="${my_var:-"the default value"}"
```

If empty values should be allowed, use: `{-}`:

```
my_var="${my_var-"the default value"}"
```


### Using sqlite for (custom) configurations
The database is accessible through the `_query` function. Of course it's
up to you to add to the database whatever you want or need, as long as
you keep the basic structure for the base tables intact.
