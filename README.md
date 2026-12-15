# ns8-glpi

[GLPI](https://glpi-project.org) IT asset management and service desk for
[NethServer 8](https://github.com/NethServer/ns8-core), with the official
[`glpi/glpi`](https://hub.docker.com/r/glpi/glpi) image (GLPI 12) and MariaDB.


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

Example:

```
api-cli run module/glpi1/configure-module --data - <<EOF
{
  "host": "glpi.domain.org",
  "http2https": true,
  "lets_encrypt": false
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

## Smarthost setting discovery

Some configuration settings, like the smarthost setup, are not part of the
`configure-module` action input: they are discovered by looking at some
Redis keys.  To ensure the module is always up-to-date with the
centralized [smarthost
setup](https://nethserver.github.io/ns8-core/core/smarthost/) every time
kickstart starts, the command `bin/discover-smarthost` runs and refreshes
the `state/smarthost.env` file with fresh values from Redis.

Furthermore if smarthost setup is changed when kickstart is already
running, the event handler `events/smarthost-changed/10reload_services`
restarts the main module service.

See also the `systemd/user/kickstart.service` file.

This setting discovery is just an example to understand how the module is
expected to work: it can be rewritten or discarded completely.

## Debug

some CLI are needed to debug

- The module runs under an agent that initiate a lot of environment variables (in /home/glpi1/.config/state), it could be nice to verify them
on the root terminal

    `runagent -m glpi1 env`

- you can become runagent for testing scripts and initiate all environment variables
  
    `runagent -m glpi1`

 the path become : 
```
    echo $PATH
    /home/glpi1/.config/bin:/usr/local/agent/pyenv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/usr/
```

- if you want to debug a container or see environment inside
 `runagent -m glpi1`
 ```
podman ps
CONTAINER ID  IMAGE                                      COMMAND               CREATED        STATUS        PORTS                    NAMES
d292c6ff28e9  localhost/podman-pause:4.6.1-1702418000                          9 minutes ago  Up 9 minutes  127.0.0.1:20015->80/tcp  80b8de25945f-infra
d8df02bf6f4a  docker.io/library/mariadb:10.11.5          --character-set-s...  9 minutes ago  Up 9 minutes  127.0.0.1:20015->80/tcp  mariadb-app
9e58e5bd676f  docker.io/library/nginx:stable-alpine3.17  nginx -g daemon o...  9 minutes ago  Up 9 minutes  127.0.0.1:20015->80/tcp  kickstart-app
```

you can see what environment variable is inside the container
```
podman exec  kickstart-app env
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
TERM=xterm
PKG_RELEASE=1
MARIADB_DB_HOST=127.0.0.1
MARIADB_DB_NAME=kickstart
MARIADB_IMAGE=docker.io/mariadb:10.11.5
MARIADB_DB_TYPE=mysql
container=podman
NGINX_VERSION=1.24.0
NJS_VERSION=0.7.12
MARIADB_DB_USER=kickstart
MARIADB_DB_PASSWORD=kickstart
MARIADB_DB_PORT=3306
HOME=/root
```

you can run a shell inside the container

```
podman exec -ti   kickstart-app sh
/ # 
```
## Testing

Test the module using the `test-module.sh` script:


    ./test-module.sh <NODE_ADDR> ghcr.io/nethserver/kickstart:latest

The tests are made using [Robot Framework](https://robotframework.org/)

## UI translation

Translated with [Weblate](https://hosted.weblate.org/projects/ns8/).

To setup the translation process:

- add [GitHub Weblate app](https://docs.weblate.org/en/latest/admin/continuous.html#github-setup) to your repository
- add your repository to [hosted.weblate.org]((https://hosted.weblate.org) or ask a NethServer developer to add it to ns8 Weblate project

## Metrics

`imageroot/bin/export-metrics` exports Prometheus metrics through the NS8 node
exporter (run every 5 minutes, no HTTP port is opened): `glpi_module_info`,
`glpi_module_configured`, `glpi_containers_running` and
`glpi_containers_total`.

Metrics are on by default. Disable them per instance with
`redis-exec HSET module/<module_id>/metrics enabled 0`, re-enable with
`enabled 1`; `METRICS_ENABLED=0` in the module environment also disables them.
