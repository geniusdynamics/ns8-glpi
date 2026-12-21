# Architecture

How ns8-glpi works inside. For the daily use of the module, see the
[admin guide](admin-guide.md).

## Network

```mermaid
flowchart LR
    B[Browser]
    subgraph NS8["NS8 node"]
        T["Traefik :443"]
        LP["LDAP proxy<br/>of the node"]
        SH["smarthost<br/>on the node or remote"]
        subgraph Pod["rootless pod glpi"]
            G["glpi-app<br/>Apache :80"]
            M["mariadb-app<br/>127.0.0.1:3306"]
        end
    end
    B -- "https://host/" --> T -- "127.0.0.1:TCP_PORT" --> G
    G --> M
    G -- "accountprovider = 10.0.2.2" --> LP
    G -- "notifications" --> SH
```

The core gives one TCP port. The pod publishes Apache on `127.0.0.1` of the
node with it, behind Traefik. Nothing else is open.

The pod uses slirp4netns with `allow_host_loopback`: the node loopback is
`10.0.2.2` inside the pod. The name `accountprovider` points to it, so GLPI
reaches the LDAP proxy of the node. A smarthost on `127.0.0.1` or
`localhost` of the node is reached on `10.0.2.2` too.

GLPI trusts the `X-Forwarded-*` headers, since only Traefik reaches the pod.
The session cookie is always secure, as Traefik forces HTTPS.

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

`glpi.service` creates the pod, with the GLPI host name as host name. It
starts `mariadb-app.service`, which waits for the database to answer, then
`glpi-app.service`. The GLPI entrypoint installs the database at the first
start, and updates its schema when the image version changes:
`bin/console database:update` runs at every start of an installed instance.
MariaDB updates its own tables with `MARIADB_AUTO_UPGRADE=1`.

`glpi-ldap-sync.timer` runs `glpi-ldap-sync.service` daily, with a random
delay up to one hour. It runs `ldap:synchronize_users` in `glpi-app`, only
while it runs. `configure-module` turns the timer on or off with
`ldap_sync`.

### Volumes and files

| Volume or file | Holds |
| --- | --- |
| `glpi-data` | GLPI configuration with `config_db.php` and `glpicrypt.key`, documents, marketplace plugins |
| `mysql-data` | MariaDB data |
| `state/database.env` | MariaDB root and GLPI database passwords, random at `create-module` |
| `state/glpi-db.env` | database settings read by the GLPI image |
| `glpi/local_define.php` | trusted proxy and forwarded headers |
| `glpi/php-ns8.ini` | secure session cookie |

Both env files hold passwords: they are written with mode 0600.

## First start

The `glpi/glpi` image installs GLPI in the empty database (`database:install`)
and writes `config_db.php` and `glpicrypt.key` in the `glpi-data` volume.
Later starts run `database:update`, which applies every schema migration of
the new release: a GLPI 11 database is migrated to GLPI 12 at the first
start of the new image.

The module does not run SQL on the GLPI database itself.

## glpi-apply-config

`glpi-apply-config` pushes the module settings into GLPI. It runs at the end
of `configure-module`, after an update, and on the `user-domain-changed`
event. It does nothing while `glpi-app` is stopped. It waits up to 10
minutes for Apache to answer, since the first start installs the database.

It writes the settings to a private env file (mode 0600, deleted after the
run), never on the command line, then runs `glpi/apply-config.php` in
`glpi-app`. The PHP script runs as the GLPI system user. Each run converges
to the same state: the general settings (`url_base`, auto-add of LDAP users,
what GLPI does to users removed from the directory), then the LDAP directory.

### LDAP directory

The directory is named `ns8-<domain>`, the default one, bound with the
credentials of the LDAP proxy, without TLS inside the node. They are read from
`agent.ldapproxy` at every run and never stored.

| | Active Directory | OpenLDAP |
| --- | --- | --- |
| Login | `sAMAccountName` | `uid` |
| Users | people, disabled accounts left out | `posixAccount` |
| Sync field | `objectGUID` | none |
| Groups | `group`, `member` | `posixGroup` |

Both use the users filter of the NS8 LDAP proxy. Group membership is read
from the group entries. GLPI disables the users removed from the directory,
and enables them again when they come back.

When the user domain is removed from the cluster, the `ns8-*` directory is
disabled, not deleted: GLPI users stay linked to it and work again if the
domain comes back.

## Inventory and deploy

`INVENTORY`, `INVENTORY_AUTH` and `DEPLOY` hold the settings. A missing value
means unmanaged, except on an instance with no host yet, a new install,
which gets inventory enabled, enrollment keys and deploy disabled. Updated,
restored and cloned instances therefore keep the inventory an admin set by
hand in GLPI.

The inventory step writes only `enabled_inventory`, `auth_required` and, for
basic authentication, a generated login and password, through
`Config::setConfigurationValues`. GLPI's own `Conf::saveConf` is not used: it
resets every inventory setting it is not given.

The GLPI Inventory plugin archive is in the module image. `glpi-apply-config`
extracts it to `/var/glpi/marketplace/glpiinventory` with a `.ns8-version`
marker, and replaces it only when that marker shows another version. A plugin
without the marker was installed by hand and is never touched. Disabling
deploy deactivates the plugin, it never uninstalls it.

The agent actions run `glpi/agents.php` in `glpi-app`: enrollment keys are
GLPI OAuth clients named `ns8-<name>` with the inventory scope. A secret is
returned only when a key is created or regenerated, `get-enrollment` lists
no secret.

## Backup and restore

Before the backup, `module-dump-state` dumps the `glpi` database to
`state/glpi.sql`. `module-cleanup-state` deletes it after. The backup holds
the dump, both database env files and the `glpi-data` volume: the dump and
the encryption key must be restored together. `mysql-data` is not backed up
as is.

`restore-module` copies the environment back, loads the dump in a temporary
MariaDB container with no network, through the `docker-entrypoint-initdb.d`
of the image, then runs `configure-module` to set the route and start the
services again. The user domain is restored too; when it is not in the
cluster, LDAP login is disabled and local accounts still work.

`clone-module` without `replace` binds the user domain and stops: the clone
has no route until it gets a new host name. With `replace`, a move, it runs
`configure-module` with the same host.

## Update

An update restarts the pod on the new images. The GLPI entrypoint migrates
the database schema, MariaDB upgrades its tables. `update-module.d` also
moves instances of the old `geniusdynamics/glpi` image to the official one,
see [admin-guide](admin-guide.md), then writes the settings into GLPI again.

## Actions

| Action | Does |
| --- | --- |
| `create-module` | random database passwords |
| `configure-module` | validates, sets the route and the environment, binds the user domain, starts the services, applies the settings |
| `get-configuration` | reads the settings, with the user domains of the cluster and the number of agents |
| `get-enrollment` | server URL, certificate fingerprint, inventory and deploy state, enrollment keys without their secret |
| `regenerate-agent-credentials` | new secret for one enrollment key, or new password for the shared login. Secrets are shown only here and at key creation, never read back |
| `add-enrollment-key`, `remove-enrollment-key` | create or delete a GLPI OAuth client named `ns8-<name>`, with the inventory scope |
| `get-health` | counters for the Status page: agents seen today or silent for 7 days, inventory and deploy state, emails waiting or failing, last run and failures of the GLPI automatic actions |
| `list-agents` | the agents GLPI knows, with tag, version, address, last contact and tasks |
| `restore-module`, `import-module` | restore the database and the settings |
| `clone-module` | binds the domain, or reconfigures a moved instance |
| `destroy-module` | releases the user domain, removes the Traefik route |
