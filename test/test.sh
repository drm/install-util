#!/usr/bin/env bash

## Runs tests
##
## Usage:
## 	./test.sh
##

# These are generated for local installs.
trap 'rm -rf '"$ROOT"'/scripts' EXIT;

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT";
# _prelude seeds config.db.sql from schema.sql when it is absent.
rm -f "$ROOT/config.db.sql"
# shellcheck disable=SC1091
source "$ROOT/../rc.sh"

fail() {
	echo "Failure: $1" >&2
	exit 2
}

assert-eq() {
	[ "$2" == "$3" ] || fail "$1: expected '$3', got '$2'"
}

init-db() {
	# schema.sql stops at v3; the engine needs node_id from v4.
	local apps=""
	for app in "$ROOT"/apps/*; do
		if [ -f "$app/install.sh" ]; then
			apps="${apps:+$apps,}('$(basename "$app")')"
		fi
	done;

	# One transaction: _sqlite_query only dumps back to config.db.sql when the
	# query ends in COMMIT, so unwrapped writes are silently discarded.
	_query <<-EOF
		BEGIN TRANSACTION;
		$(cat "$ROOT/../sql/upgrade-v4.sql")
		$(cat "$ROOT/../sql/upgrade-v5.sql")
		COMMIT;
	EOF

	# server.name is the ssh alias (see 'only use ssh alias' in the log), so the
	# local target must literally be named 'local' and the remote ones must match
	# a Host block in ssh/config.
	_query <<-EOF
		BEGIN TRANSACTION;
		INSERT INTO app(name) VALUES $apps;
		INSERT INTO env(name) VALUES('local'), ('remote');
		INSERT INTO server(name, kind, role) VALUES
			('local',                  'local',    'compute'),
			('install-util-remote',    'external', 'compute'),
			('install-util-remote-2',  'external', 'edge');
		INSERT INTO deployment(app_name, env_name, server_name, node_id)
			SELECT name, 'local',  'local',               1 FROM app;
		INSERT INTO deployment(app_name, env_name, server_name, node_id)
			SELECT name, 'remote', 'install-util-remote', 1 FROM app;
		-- second node on a different server, to exercise (env, server) addressing
		INSERT INTO deployment(app_name, env_name, server_name, node_id)
			VALUES('multi-server', 'remote', 'install-util-remote-2', 2);
		COMMIT;
	EOF
}

generate-ssh-env() {
	trap 'docker rm -f install-util-remote >/dev/null 2>&1' EXIT
	./install.sh local remote-docker

	docker cp "install-util-remote:/root/.ssh/id_rsa" "$ROOT/ssh/id_rsa"
	rm -f "$ROOT/ssh/known_hosts"
	# Two aliases onto the same container: enough to prove the engine visits
	# each server of a multi-server deployment, without a second container.
	cat <<-EOF > "$ROOT"/ssh/config
	Host install-util-remote install-util-remote-2
	  HostName 127.0.0.1
	  Port 22220
	  User root
	  IdentityFile $ROOT/ssh/id_rsa
	  UserKnownHostsFile $ROOT/ssh/known_hosts
	EOF

	# _prelude ran before this file existed, so it fell back to /dev/null.
	export SSH_CONFIG="$ROOT/ssh/config"

	# The container is up as soon as `docker run -d` returns, but sshd is not.
	local _i
	for _i in $(seq 1 30); do
		if ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=2 install-util-remote true 2>/dev/null; then
			return 0
		fi
		sleep 1
	done
	fail "sshd in install-util-remote did not come up"
}

run-tests() {
	for f in "$ROOT"/apps/*/expect*.txt; do
		filename="$(basename "$f" .txt)"
		ENV="${filename/expect./}"
		app="$(basename "$(dirname "$f")")";
		output=$(ENV="$ENV" install "$app" 2>&1)
		if ! diff <(echo "$output") "$f"; then
			echo "Failure!"
			exit 2;
		fi
	done;
}

## The v5 reference SQL must only ever add.
test-schema-is-additive() {
	for column in sudo installed_describe; do
		assert-eq "deployment.$column" \
			"$(_query <<< "SELECT COUNT(1) FROM pragma_table_info('deployment') WHERE name='$column'")" "1"
	done
	for column in kind role host_name; do
		assert-eq "server.$column" \
			"$(_query <<< "SELECT COUNT(1) FROM pragma_table_info('server') WHERE name='$column'")" "1"
	done
	assert-eq "meta exists" \
		"$(_query <<< "SELECT COUNT(1) FROM sqlite_master WHERE type='table' AND name='meta'")" "1"

	# The addressing scheme five other projects depend on must survive.
	assert-eq "app.ip_suffix kept" \
		"$(_query <<< "SELECT COUNT(1) FROM pragma_table_info('app') WHERE name='ip_suffix'")" "1"
	assert-eq "env.ip_prefix kept" \
		"$(_query <<< "SELECT COUNT(1) FROM pragma_table_info('env') WHERE name='ip_prefix'")" "1"
	assert-eq "vw_app kept" \
		"$(_query <<< "SELECT COUNT(1) FROM sqlite_master WHERE name='vw_app'")" "1"

	# v5 must not rebuild deployment: a rebuild would drop project-added columns
	# and project views, and would impose this schema's CHECK (node_id >= 1) on
	# consumers that use node_id=0.
	assert-eq "deployment pk unchanged" \
		"$(_query <<< "SELECT group_concat(name, ',') FROM pragma_table_info('deployment') WHERE pk > 0 ORDER BY pk")" \
		"app_name,env_name,node_id"
}

## SERVER and ROLE narrow a deployment that spans several servers in one env.
test-deployment-filters() {
	assert-eq "both servers visited" \
		"$(ENV=remote install multi-server 2>&1)" \
		"$(printf 'on install-util-remote\non install-util-remote-2')"
	assert-eq "SERVER filter" \
		"$(ENV=remote SERVER=install-util-remote-2 install multi-server 2>&1)" "on install-util-remote-2"
	assert-eq "NODE_ID filter" \
		"$(ENV=remote NODE_ID=2 install multi-server 2>&1)" "on install-util-remote-2"
	assert-eq "ROLE filter" \
		"$(ENV=remote ROLE=edge install multi-server 2>&1)" "on install-util-remote-2"
}

## (D)ry run must not execute the script nor write to the target.
test-dry-run() {
	local output; output="$(ENV=remote DEBUG=D install debug 2>&1)"
	# The command preview also mentions DEBUG=D, so match the app's own output
	# line, which is exactly what install.sh echoes when it runs.
	if grep -qx 'DEBUG=D' <<< "$output"; then
		fail "dry run executed the remote script"
	fi
	grep -q 'install-util-remote' <<< "$output" || fail "dry run printed no command preview"
}

init-db
generate-ssh-env
run-tests
test-schema-is-additive
test-deployment-filters
test-dry-run

echo "All good!"
