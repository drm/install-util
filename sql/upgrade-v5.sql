-- Reference SQL, applied by hand. Read it, adapt it to your database, apply it.
-- There is no migration runner: the six consuming projects have genuinely
-- different schemas and reconciling them is a judgement call, not a script.
--
-- Ownership rule, so it stays possible to tell what is safe to touch: the
-- framework owns exactly the columns the framework's own code reads -- the key
-- columns of app/env/server/deployment, deployment.sudo, server.kind/role/
-- host_name, and meta. Everything else is the project's: version, publish_port,
-- internal_port, ordinal, description, is_auto_install, services_env,
-- app.ip_suffix, env.ip_prefix, vw_app and every vm* table. Framework SQL only
-- ever adds; dropping anything is a project decision, made in that project.
--

ALTER TABLE deployment ADD COLUMN sudo boolean not null default false;
ALTER TABLE deployment ADD COLUMN installed_describe text;

ALTER TABLE server ADD COLUMN kind text;                             -- metal | vm | external | local
ALTER TABLE server ADD COLUMN role text;                             -- hypervisor | edge | compute | router
ALTER TABLE server ADD COLUMN host_name text references server(name);

-- Self-describing database. Hand-maintained: update it when you apply SQL.
CREATE TABLE meta(
	schema_version int not null,
	install_util_describe text,
	project_describe text
);

-- Deliberately absent, because each of these breaks a live consumer:
--
--   CHECK (node_id >= 1)      some consumers use node_id=0 throughout.
--   UPDATE ... node_id=1      renumbering changes the remote artifact path
--                             ~/scripts/$app/$ENV/$node_id/ for every one of
--                             them, forcing a full re-sync for no gain.
--   widening deployment's PK  unnecessary: node_id already distinguishes
--                             deployments of one app within one env, and
--                             _cfg_get_ssh(app, env, node_id) already resolves
--                             the server per node. Two hypervisors are two
--                             node_id rows. A rebuild would also have to carry
--                             project columns and project views across, and
--                             ALTER TABLE ... RENAME validates view bodies.
--   dropping app.ip_suffix,   five projects store real docker subnets there and
--   env.ip_prefix, vw_app     read vw_app.ip from vars.sh for static container
--                             IPs. Project-owned; drop them in the project that
--                             wants them gone, not here.
