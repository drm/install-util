-- Reference SQL, applied by hand. Adapt it to your database; see docs/UPGRADING.md.
-- Additive only: the framework owns just the columns its own code reads, and
-- never drops or rebuilds. Skip any statement your database already satisfies
-- (some already have one or both).

ALTER TABLE deployment ADD COLUMN sudo boolean not null default false;
ALTER TABLE deployment ADD COLUMN version text;

ALTER TABLE server ADD COLUMN kind text;                             -- metal | vm | external | local
ALTER TABLE server ADD COLUMN role text;                             -- hypervisor | edge | compute | router
ALTER TABLE server ADD COLUMN host_name text references server(name);

-- Hand-maintained record of what was applied.
CREATE TABLE meta(
	schema_version int not null,
	install_util_describe text,
	project_describe text
);

-- Deliberately absent: CHECK (node_id >= 1) and any node_id renumbering, which
-- break at least one consumer; widening deployment's primary key, which is unnecessary
-- and would drop project columns and views; dropping app.ip_suffix,
-- env.ip_prefix or vw_app, which five projects use for container addressing.
