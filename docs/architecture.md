# Architecture

How ns8-glpi works inside. For the daily use of the module, see the
[admin guide](admin-guide.md).

## Network

```mermaid
flowchart LR
    B[Browser]
    subgraph NS8["NS8 node"]
        T["Traefik :443"]
        SH["smarthost<br/>on the node or remote"]
        subgraph Pod["rootless pod glpi"]
            G["glpi-app<br/>Apache :80"]
            M["mariadb-app<br/>127.0.0.1:3306"]
        end
    end
    B -- "https://host/" --> T -- "127.0.0.1:TCP_PORT" --> G
    G --> M
    G -- "notifications" --> SH
```

The core gives one TCP port. The pod publishes Apache on `127.0.0.1` of the
node with it, behind Traefik. Nothing else is open.

## Components

| Container | Image | Role |
| --- | --- | --- |
| `glpi-app` | `docker.io/glpi/glpi` | GLPI, Apache and PHP |
| `mariadb-app` | `docker.io/mariadb`, 10.11 LTS | database `glpi`, `utf8mb4` |

GLPI 12 requires PHP 8.3 or later, provided by the official image, and
MariaDB 10.11 or later or MySQL 8.0. The module stays on the MariaDB 10.11
LTS branch: it is the minimum GLPI 12 supports, and a database major
upgrade is kept out of an application major upgrade.

### Systemd units

`glpi.service` creates the pod. It starts `mariadb-app.service`, which waits
for the database to answer, then `glpi-app.service`. The GLPI entrypoint
installs the database at the first start, and updates its schema when the
image version changes: `bin/console database:update` runs at every start of
an installed instance. MariaDB updates its own tables with
`MARIADB_AUTO_UPGRADE=1`.

### Volumes and files

| Volume or file | Holds |
| --- | --- |
| `glpi-data` | GLPI configuration with `config_db.php` and `glpicrypt.key`, documents, marketplace plugins |
| `mysql-data` | MariaDB data |
| `state/database.env` | MariaDB root and GLPI database passwords, random at `create-module` |
| `state/glpi-db.env` | database settings read by the GLPI image |

Both env files hold passwords: they are written with mode 0600.

## First start

The `glpi/glpi` image installs GLPI in the empty database (`database:install`)
and writes `config_db.php` and `glpicrypt.key` in the `glpi-data` volume.
Later starts run `database:update`, which applies every schema migration of
the new release: a GLPI 11 database is migrated to GLPI 12 at the first
start of the new image.

The module does not run SQL on the GLPI database itself.

## Backup and restore

Before the backup, `module-dump-state` dumps the `glpi` database to
`state/glpi.sql`. `module-cleanup-state` deletes it after. The backup holds
the dump, both database env files and the `glpi-data` volume: the dump and
the encryption key must be restored together. `mysql-data` is not backed up
as is.

`restore-module` copies the environment back, loads the dump in a temporary
MariaDB container with no network, through the `docker-entrypoint-initdb.d`
of the image, then runs `configure-module` to set the route and start the
services again.

## Update

An update restarts the pod on the new images. The GLPI entrypoint migrates
the database schema, MariaDB upgrades its tables. `update-module.d` also
moves instances of the old `geniusdynamics/glpi` image to the official one,
see [admin-guide](admin-guide.md).

## Actions

| Action | Does |
| --- | --- |
| `create-module` | random database passwords |
| `configure-module` | validates, sets the route and the environment, starts the services |
| `get-configuration` | reads the settings |
| `restore-module`, `import-module` | restore the database and the settings |
| `destroy-module` | removes the Traefik route |
