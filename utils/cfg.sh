## Config lookups shared by project vars.sh files.
## Argument order is load-bearing: consumers call these from vars.sh.

## Container IP as env.ip_prefix.app.ip_suffix; empty if the project has no vw_app.
_cfg_get_ip() {
	local env="$1"
	local app="$2"
	if [ "$(_query <<< "SELECT COUNT(1) FROM sqlite_master WHERE name='vw_app'")" == "0" ]; then
		return 0
	fi
	_query <<< "SELECT ip FROM vw_app WHERE app_name='$app' AND env_name='$env'"
}

## The docker subnet prefix for an environment.
_cfg_get_subnet() {
	_query <<< "SELECT ip_prefix FROM env WHERE name='$1'"
}

## The server an app is deployed on, so docker names can track it, not the project.
_cfg_get_namespace() {
	local app="$1"
	local env="$2"
	_query <<< "SELECT server_name FROM deployment WHERE app_name='$app' AND env_name='$env' AND node_id='${3:-1}'"
}
