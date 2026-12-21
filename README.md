# ns8-glpi

[GLPI](https://glpi-project.org) IT asset management and service desk for
[NethServer 8](https://github.com/NethServer/ns8-core), with the official
[`glpi/glpi`](https://hub.docker.com/r/glpi/glpi) image (GLPI 12) and MariaDB.

## Documentation

- [Admin guide](docs/admin-guide.md): install, settings, user domain, backup
  and restore, upgrade, troubleshooting.
- [Agent guide](docs/agent-guide.md): enrollment keys, install commands for
  Windows, Linux and macOS, and package deployment.
- [Architecture](docs/architecture.md): containers, what the module writes
  into GLPI, backup, actions.

## Install

Instantiate the module with:

    add-module ghcr.io/geniusdynamics/glpi:latest 1

The output of the command will return the instance name.
Output example:

    {"module_id": "glpi1", "image_name": "glpi", "image_url": "ghcr.io/geniusdynamics/glpi:latest"}

## Configure

Let's assume that the instance is named `glpi1`.

Launch `configure-module`, by setting the following parameters:
- `host`: a fully qualified domain name for the application
- `http2https`: enable or disable HTTP to HTTPS redirection (true/false)
- `lets_encrypt`: enable or disable Let's Encrypt certificate (true/false)
- `user_domain`: NS8 user domain for LDAP login, empty for local accounts only
- `ldap_sync`: synchronize the domain users every day (true/false)

Example:

```
api-cli run module/glpi1/configure-module --data - <<EOF
{
  "host": "glpi.example.org",
  "http2https": true,
  "lets_encrypt": false,
  "user_domain": "",
  "ldap_sync": false
}
EOF
```

The above command will:
- start and configure the glpi instance
- configure a virtual host for Traefik to access the instance

## First login

At its first start the `glpi/glpi` image installs GLPI in the module
database. Log in with the GLPI default accounts and change their passwords
at once (GLPI lists them on its home page): `glpi`/`glpi` (super-admin),
`tech`/`tech`, `normal`/`normal` and `post-only`/`postonly`.

At every start the image also updates the database schema, after an update
of the module to a newer GLPI version. The first start can take a few
minutes while GLPI installs or upgrades the database.

## Upgrade notes

The official `glpi/glpi` image keeps the same `GLPI_DB_*` environment
variables and `/var/glpi` volume layout between GLPI 11 and GLPI 12. GLPI 12
requires PHP >= 8.3 (provided by the image, currently PHP 8.5) and
MariaDB >= 10.11: the module stays on the MariaDB 10.11 branch, so no
database server upgrade or dump/restore is required.

Always back up the instance before a major GLPI upgrade. A module backup
holds a dump of the `glpi` database, `glpi-db.env`, `database.env` and the
`glpi-data` volume (configuration including `glpicrypt.key`, documents and
marketplace plugins).

Check that installed marketplace plugins support GLPI 12, or disable them
before updating: an incompatible plugin can break the schema update or the
interface. Plugin files remain in `glpi-data/marketplace` and are never
deleted by the module. Install GLPI 12 compatible versions from the
marketplace after the update. After a GLPI update users have to log in again,
because the session cookie name includes the GLPI version.

### From GLPI 11

Updating the module to GLPI 12 keeps the database and the `glpi-data`
volume. On the first start the image runs `database:update` and upgrades the
schema from GLPI 11 to GLPI 12 before Apache starts. Tickets, assets, users,
settings and documents are preserved.

The legacy REST API still works in GLPI 12 at the same `/apirest.php` URL
(now served by the Symfony router instead of a PHP script in the GLPI root):
`/apirest.php/initSession` with `App-Token` and a user token, the flow used
by `ns8-cmdb-sync`, keeps working with the existing API client and tokens.
As before, the API must be enabled in the GLPI configuration.

### From GLPI 10

Releases up to 2.0.0 ran the `geniusdynamics/glpi` image (GLPI 10). Updating
the module to a current release:

- converts `glpi-db.env` to the `GLPI_DB_*` settings of the official image;
- copies the GLPI `config` (database settings and the `glpicrypt.key`
  encryption key), `files` and `marketplace` directories from the old
  `glpi_html` volume to the new `glpi-data` volume;
- starts GLPI 12, which updates the database schema from GLPI 10.

Back up the instance before updating. Plugins installed in the old
`plugins` directory are not copied: install their GLPI 12 versions from the
marketplace. The old `glpi_html` volume is left in place; once GLPI 12 works,
remove it with `runagent -m glpi1 podman volume rm glpi_html`. Backups of the
old releases restore the same way.
>>>>>>> origin/main

## Get the configuration
You can retrieve the configuration with

```
api-cli run get-configuration --agent module/glpi1
```

## Update Module
You can forcefully update with

```shell
api-cli run update-module --data '{"module_url":"ghcr.io/geniusdynamics/glpi:latest","instances":["glpi1"],"force":true}'
```

## Uninstall

To uninstall the instance:

    remove-module --no-preserve glpi1

## Debug

Enter the module environment:

    runagent -m glpi1

List the containers of the module:

    runagent -m glpi1 podman ps

Show the environment of a container:

    runagent -m glpi1 podman exec glpi-app env

Run a shell in the GLPI container:

    runagent -m glpi1 podman exec -ti glpi-app bash

## Testing

Test the module using the `test-module.sh` script:

    ./test-module.sh <NODE_ADDR> ghcr.io/geniusdynamics/glpi:latest

The tests are made using [Robot Framework](https://robotframework.org/) and
cover the install, the configuration, the data, a full backup and restore,
and the removal.

## UI translation

Translated with [Weblate](https://hosted.weblate.org/projects/ns8/).

To setup the translation process:

- add [GitHub Weblate app](https://docs.weblate.org/en/latest/admin/continuous.html#github-setup) to your repository
- add your repository to [hosted.weblate.org](https://hosted.weblate.org) or ask a NethServer developer to add it to ns8 Weblate project

## Metrics

`imageroot/bin/export-metrics` exports Prometheus metrics through the NS8 node
exporter (run every 5 minutes, no HTTP port is opened): `glpi_module_info`,
`glpi_module_configured`, `glpi_containers_running` and
`glpi_containers_total`.

Metrics are on by default. Disable them per instance with
`redis-exec HSET module/<module_id>/metrics enabled 0`, re-enable with
`enabled 1`; `METRICS_ENABLED=0` in the module environment also disables them.
