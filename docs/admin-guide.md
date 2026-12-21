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
api-cli run module/glpi1/configure-module --data '{"host": "glpi.example.org", "http2https": true, "lets_encrypt": false}'
```

- `host`: host name of GLPI, with at least one dot. It must not be used by
  another route of Traefik.
- `http2https`: redirect HTTP to HTTPS (true/false).
- `lets_encrypt`: request a Let's Encrypt certificate (true/false). Needs a
  public name pointing to the node.

Read the settings with `api-cli run module/glpi1/get-configuration`.

The first start installs the GLPI database, it takes about one minute. Open
`https://glpi.example.org/` and log in with the GLPI default accounts, and
change their passwords at once (GLPI lists them on its home page):
`glpi`/`glpi` (super-admin), `tech`/`tech`, `normal`/`normal` and
`post-only`/`postonly`.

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
