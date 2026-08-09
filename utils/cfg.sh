## Config lookups shared by project vars.sh files.
##
## Argument order here is the framework's historical one and is load-bearing:
## consumers call these from vars.sh. A project may override any of them in
## project.sh (sourced later, so it wins), but _check_overrides will say so.

## The container IP for an app in an environment, as env.ip_prefix.app.ip_suffix.
## Empty when the project does not use the vw_app addressing scheme.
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

## The server an app is deployed on. Lets docker resource names track the
## server rather than the project, so apps on different servers do not collide.
_cfg_get_namespace() {
	local app="$1"
	local env="$2"
	_query <<< "SELECT server_name FROM deployment WHERE app_name='$app' AND env_name='$env' AND node_id='${3:-1}'"
}
