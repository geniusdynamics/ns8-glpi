<?php

/*
 * Copyright (C) 2026 Nethesis S.r.l.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Apply the NS8 module settings to the GLPI database.
 * Run inside the glpi-app container, settings come from NS8_* environment variables.
 * Idempotent: every run converges to the same state.
 */

require '/var/www/glpi/vendor/autoload.php';

$kernel = new \Glpi\Kernel\Kernel();
$kernel->boot();

const NS8_LDAP_PREFIX = 'ns8-';

function env(string $name, string $default = ''): string
{
    $value = getenv($name);
    return $value === false ? $default : $value;
}

function logmsg(string $message): void
{
    fwrite(STDERR, $message . PHP_EOL);
}

function fail(string $message): never
{
    logmsg('ERROR: ' . $message);
    exit(1);
}

function apply_general_config(): void
{
    Config::setConfigurationValues('core', [
        'url_base'               => 'https://' . env('NS8_HOST'),
        'is_users_auto_add'      => 1,
        'user_deleted_ldap_user' => AuthLDAP::DELETED_USER_ACTION_USER_DISABLE,
        'user_restored_ldap'     => AuthLDAP::RESTORED_USER_ENABLE,
    ]);
    logmsg('General settings applied');
}

/** Return the ns8-* LDAP directories, keyed by id. */
function find_ns8_directories(): array
{
    global $DB;

    $directories = [];
    foreach ($DB->request(['FROM' => AuthLDAP::getTable(), 'WHERE' => ['name' => ['LIKE', NS8_LDAP_PREFIX . '%']]]) as $row) {
        $directories[$row['id']] = $row;
    }
    return $directories;
}

// Keep the directory: GLPI users stay linked to it and work again if the domain comes back
function deactivate_directory(int $id, array $row): void
{
    if ($row['is_active'] || $row['is_default']) {
        (new AuthLDAP())->update(['id' => $id, 'is_active' => 0, 'is_default' => 0]);
        logmsg("Disabled LDAP directory {$row['name']}");
    }
}

function apply_ldap_directory(string $domain): int
{
    $is_ad = env('NS8_LDAP_SCHEMA') === 'ad';
    $name = NS8_LDAP_PREFIX . $domain;

    $input = [
        'name'               => $name,
        'host'               => env('NS8_LDAP_HOST'),
        'port'               => (int) env('NS8_LDAP_PORT'),
        'basedn'             => env('NS8_LDAP_BASE_DN'),
        'rootdn'             => env('NS8_LDAP_BIND_DN'),
        'rootdn_passwd'      => env('NS8_LDAP_BIND_PASSWORD'),
        'use_bind'           => 1,
        // The NS8 LDAP proxy listens on the node loopback only: no TLS inside the node
        'use_tls'            => 0,
        'is_active'          => 1,
        'is_default'         => 1,
        'email1_field'       => 'mail',
        'phone_field'        => 'telephonenumber',
        'mobile_field'       => 'mobile',
        'comment'            => 'Managed by NethServer 8, changes are overwritten',
        // Group membership is read from the group entries, it works for both schemas
        'group_search_type'  => AuthLDAP::GROUP_SEARCH_GROUP,
        'group_field'        => '',
    ];
    if ($is_ad) {
        $input += [
            'condition'          => '(&(objectClass=user)(objectCategory=person)(!(userAccountControl:1.2.840.113556.1.4.803:=2))' . env('NS8_LDAP_USERS_FILTER') . ')',
            'login_field'        => 'samaccountname',
            'sync_field'         => 'objectguid',
            'group_condition'    => '(objectClass=group)',
            'group_member_field' => 'member',
            'use_dn'             => 1,
            'can_support_pagesize' => 1,
            'pagesize'           => 1000,
            'realname_field'     => 'sn',
            'firstname_field'    => 'givenname',
        ];
    } else {
        $input += [
            'condition'          => '(&(objectClass=posixAccount)' . env('NS8_LDAP_USERS_FILTER') . ')',
            'login_field'        => 'uid',
            'sync_field'         => '',
            'group_condition'    => '(objectClass=posixGroup)',
            'group_member_field' => 'memberuid',
            'use_dn'             => 0,
            // NS8 OpenLDAP splits the display name badly into cn and sn, displayName is clean
            'realname_field'     => 'displayname',
            'firstname_field'    => '',
        ];
    }

    $directory = new AuthLDAP();
    $existing = null;
    foreach (find_ns8_directories() as $id => $row) {
        if ($row['name'] === $name) {
            $existing = $id;
        } else {
            deactivate_directory($id, $row);
        }
    }

    if ($existing === null) {
        $existing = $directory->add($input);
        if (!$existing) {
            fail("cannot create LDAP directory $name");
        }
        logmsg("Created LDAP directory $name");
    } else {
        if (!$directory->update(['id' => $existing] + $input)) {
            fail("cannot update LDAP directory $name");
        }
        logmsg("Updated LDAP directory $name");
    }
    return (int) $existing;
}

function apply_ldap(): void
{
    $domain = env('NS8_LDAP_DOMAIN');
    if ($domain === '') {
        foreach (find_ns8_directories() as $id => $row) {
            deactivate_directory($id, $row);
        }
        return;
    }

    apply_ldap_directory($domain);
}

\Session::callAsSystem(function () {
    apply_general_config();
    apply_ldap();
});
