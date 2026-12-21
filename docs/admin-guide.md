# Admin guide

This guide is for the NS8 administrator who runs the module. How the module
works inside is in [architecture](architecture.md).

The examples use the instance `glpi1`.

## Install

```sh
add-module ghcr.io/geniusdynamics/glpi:latest 1
```

The output of the command returns the instance name, for example `glpi1`.

The `glpi-data` volume can go on an additional disk at install. It holds the
GLPI configuration, the encryption key, the documents and the marketplace
plugins. Several instances can run on one node, each with its own host name.

## Configure

Fill in the Settings page, or run `configure-module`:

```sh
api-cli run module/glpi1/configure-module --data '{"host": "glpi.example.org", "http2https": true, "lets_encrypt": false, "user_domain": "ad.example.org", "ldap_sync": true}'
```

- `host`: host name of GLPI, with at least one dot. It must not be used by
  another route of Traefik.
- `http2https`: redirect HTTP to HTTPS (true/false).
- `lets_encrypt`: request a Let's Encrypt certificate (true/false). Needs a
  public name pointing to the node.
- `user_domain`: NS8 user domain for LDAP login, OpenLDAP or Active
  Directory. It must exist in the cluster. Empty for local accounts only.
- `ldap_sync`: synchronize the domain users every day (true/false). Always
  off without a user domain.

Read the settings with `api-cli run module/glpi1/get-configuration`.

The first start installs the GLPI database, it takes about one minute. Open
`https://glpi.example.org/` and log in with the GLPI default accounts, and
change their passwords at once (GLPI lists them on its home page):
`glpi`/`glpi` (super-admin), `tech`/`tech`, `normal`/`normal` and
`post-only`/`postonly`.

## Users and groups

Domain users log in with their domain account: the `sAMAccountName` on
Active Directory, the `uid` on OpenLDAP. Disabled Active Directory accounts
cannot log in. GLPI creates the account at the first login with the
Self-Service profile, and updates the user data at each login.

With `ldap_sync`, the timer `glpi-ldap-sync.timer` runs once a day, at a
random time in the first hour. It updates the names and emails, disables the
users removed from the domain, and enables them again if they come back.

The local `glpi` account always works, even when the domain is down.

The LDAP directory `ns8-<domain>` in GLPI is rewritten at each configuration:
a change made to it in the GLPI interface is lost.

### When the user domain goes away

If the user domain is unreachable, the LDAP directory is kept as it is.

If the user domain is removed from the cluster, the LDAP directory is
disabled but not deleted. GLPI users stay linked to it and work again if the
domain comes back. Local accounts still work. The same happens after a
restore or a clone on a cluster without that domain.

## Upgrade

The GLPI image updates the database schema at startup when its version
changes. MariaDB updates its own tables too.

- GLPI 12 migrates a GLPI 10 or GLPI 11 database directly at the first start:
  every migration since 0.85.5 is in the release.
- Back up the instance before an upgrade to a new GLPI major version, and
  check that your plugins support it.
- Renovate opens the image update pull requests. A GLPI major version is
  never automerged.

The version in `build-images.sh` is the one the module packages. An instance
keeps its data across the upgrade: the database is in `mysql-data` and the
files in `glpi-data`.

## Update from GLPI 10

Releases up to 2.0.0 ran the `geniusdynamics/glpi` image (GLPI 10). Updating
the module to this version:

- converts `glpi-db.env` to the `GLPI_DB_*` settings of the official image;
- copies the GLPI `config` (database settings and the `glpicrypt.key`
  encryption key), `files` and `marketplace` directories from the old
  `glpi_html` volume to the new `glpi-data` volume;
- starts GLPI, which updates the database schema.

Back up the instance before updating. Plugins installed in the old
`plugins` directory are not copied: install their GLPI 12 versions from the
marketplace. The old `glpi_html` volume is left in place; once GLPI works,
remove it with `runagent -m glpi1 podman volume rm glpi_html`.

## Backup, restore and clone

The backup holds a dump of the database, the database passwords and the
`glpi-data` volume. The passwords must match `config_db.php`, stored in the
volume, so they go together.

A restore gives back the settings, the data and the files. A clone has no
web route until it gets a new host name in Settings.

## Uninstall

```sh
remove-module --no-preserve glpi1
```

## Troubleshooting

Read the logs of the module in the NS8 interface, or on the node:

```sh
journalctl _UID=$(id -u glpi1) -f
```

Show the module environment:

```sh
runagent -m glpi1 env
```

Run a shell in the GLPI container:

```sh
runagent -m glpi1 podman exec -ti glpi-app bash
```

Run the GLPI console:

```sh
runagent -m glpi1 podman exec -ti glpi-app php /var/www/glpi/bin/console list
```

The first start takes about one minute: GLPI installs its database. Check
the schema state with:

```sh
runagent -m glpi1 podman exec glpi-app php /var/www/glpi/bin/console db:is_up_to_date
```

Domain users cannot log in: check that the domain is reachable, then run
`glpi-apply-config` and read its output. It names the step that failed.

```sh
runagent -m glpi1 glpi-apply-config
```

Run the user synchronization now:

```sh
runagent -m glpi1 systemctl --user start glpi-ldap-sync.service
```
