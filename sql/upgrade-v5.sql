-- Reference SQL, applied by hand. Adapt it to your database and skip any
-- statement it already satisfies; see docs/UPGRADING.md.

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
