*** Settings ***
Library    SSHLibrary
Resource    api.resource

*** Variables ***
${HOST}    glpi.example.org
${SCENARIO}    install
${GENFORGE_URL}    https://forge.genius.ke/ns8/updates/
${BASE_CONFIG}    "host":"${HOST}","http2https":true,"lets_encrypt":false,"user_domain":"","ldap_sync":false
# Boots the GLPI kernel in glpi-app, so the tests use its own classes. Single quotes stay out of the PHP code.
${GLPI_PHP}    podman exec glpi-app php -d display_errors=stderr -r 'require "/var/www/glpi/vendor/autoload.php"; (new Glpi\\Kernel\\Kernel())->boot();
# The rows the tests read back, written as the glpi super-admin through GLPI classes like the UI does
${FILL_DATA}       $u = new User(); $u->getFromDBbyName("glpi"); $_SESSION["glpiID"] = $u->getID(); $_SESSION["glpiname"] = "glpi"; $_SESSION["glpiactive_entity"] = 0; $_SESSION["glpiactiveentities"] = [0]; $_SESSION["glpiactiveentities_string"] = chr(39)."0".chr(39); $_SESSION["glpiactiveprofile"] = ["id" => 4, "interface" => "central"]; $pc = new Computer(); $pcid = $pc->add(["name" => "ci-update-pc", "serial" => "CI-SERIAL-42", "entities_id" => 0]); $t = new Ticket(); $tid = $t->add(["name" => "ci-update-ticket", "content" => "Ticket saved by the CI", "entities_id" => 0, "_skip_auto_assign" => true, "items_id" => ["Computer" => [$pcid]]]); $f = new ITILFollowup(); $fid = $f->add(["itemtype" => "Ticket", "items_id" => $tid, "content" => "Followup saved by the CI"]); if (!$pcid || !$tid || !$fid) { fwrite(STDERR, "add failed"); exit(1); } echo json_encode(["computer" => $pcid, "ticket" => $tid]);

*** Keywords ***
HTTP code
    [Arguments]    ${url}    ${options}=${EMPTY}
    ${code} =    Execute Command    curl -sk ${options} -o /dev/null -w "\%{http_code}" -H "Host: ${HOST}" ${url}
    RETURN    ${code}

GLPI answers
    ${code} =    HTTP code    https://127.0.0.1/    -L
    Should Be Equal    ${code}    200

GLPI php
    [Arguments]    ${code}
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} ${GLPI_PHP} ${code}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    ${output}
    RETURN    ${output}


Check GLPI version and REST API
    ${version}  ${rc} =    Execute Command    runagent -m ${module_id} podman exec glpi-app php /var/www/glpi/bin/console --version
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${image} =    Execute Command    runagent -m ${module_id} printenv GLPI_IMAGE
    ${tag} =    Evaluate    $image.rsplit(":", 1)[1]
    Should Contain    ${version}    GLPI CLI ${tag}
    # Legacy REST API: the endpoint must answer (400 API disabled or missing app token), not 404
    ${code} =    Execute Command    curl -sk --resolve ${HOST}:443:127.0.0.1 -o /dev/null -w "\%{http_code}" https://${HOST}/apirest.php/initSession
    Should Be Equal    ${code}    400
    ${body} =    Execute Command    curl -sk --resolve ${HOST}:443:127.0.0.1 https://${HOST}/apirest.php/initSession
    Should Match Regexp    ${body}    API disabled|ERROR_APP_TOKEN


Saved data
    [Arguments]    ${pcid}    ${tid}
    ${output} =    GLPI php    $pc = new Computer(); $pc->getFromDB(${pcid}); $t = new Ticket(); $t->getFromDB(${tid}); echo json_encode([$pc->fields["name"], $pc->fields["serial"], $t->fields["name"], strip_tags(html_entity_decode($t->fields["content"])), countElementsInTable("glpi_items_tickets", ["tickets_id" => ${tid}, "itemtype" => "Computer", "items_id" => ${pcid}]), countElementsInTable("glpi_itilfollowups", ["itemtype" => "Ticket", "items_id" => ${tid}])]);
    RETURN    ${output}

*** Test Cases ***
Check if glpi is installed correctly
    # The update scenario starts from the stable release in GenForge (currently GLPI 11)
    IF    '${SCENARIO}' == 'update'
        ${rc} =    Execute Command
        ...    api-cli run add-repository --data '{"name":"genforge","url":"${GENFORGE_URL}","status":true}'
        ...    return_rc=True  return_stdout=False
        Should Be Equal As Integers    ${rc}  0
        ${image} =    Set Variable    glpi
    ELSE
        ${image} =    Set Variable    ${IMAGE_URL}
    END
    ${output}  ${rc} =    Execute Command    add-module ${image} 1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    &{output} =    Evaluate    ${output}
    Set Suite Variable    ${module_id}    ${output.module_id}

Check if glpi can be configured
    ${rc} =    Execute Command    api-cli run module/${module_id}/configure-module --data '{${BASE_CONFIG}}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${output}  ${rc} =    Execute Command    api-cli run module/${module_id}/get-configuration
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    &{config} =    Evaluate    json.loads('''${output}''')    modules=json
    Should Be Equal    ${config.host}    ${HOST}

Check the database secrets are private
    # Both files hold database passwords: owner only, and no secret in the environment
    ${output} =    Execute Command    runagent -m ${module_id} stat -c '\%a \%n' database.env glpi-db.env
    Should Be Equal    ${output}    600 database.env\n600 glpi-db.env
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} grep -c PASSWORD environment
    ...    return_rc=True
    Should Not Be Equal As Integers    ${rc}  0

Check an unknown user domain is refused
    Skip If    '${SCENARIO}' != 'install'    scenario is ${SCENARIO}: the new features are checked on a new install
    ${output} =    Run task    module/${module_id}/configure-module    {"host":"${HOST}","http2https":true,"lets_encrypt":false,"user_domain":"missing.example.org","ldap_sync":false}
    ...    decode_json=${FALSE}    rc_expected=2
    Should Contain    ${output}    user_domain_not_found

Check the LDAP settings are saved
    Skip If    '${SCENARIO}' != 'install'    scenario is ${SCENARIO}: the new features are checked on a new install
    # No user domain in the CI cluster: the sync is always off without one
    Run task    module/${module_id}/configure-module    {${BASE_CONFIG},"ldap_sync":true}
    ${config} =    Run task    module/${module_id}/get-configuration    {}
    Should Be Equal    ${config['user_domain']}    ${EMPTY}
    Should Not Be True    ${config['ldap_sync']}
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} systemctl --user is-enabled glpi-ldap-sync.timer
    ...    return_rc=True
    Should Not Be Equal As Integers    ${rc}  0

Check the agent settings of a new install
    Skip If    '${SCENARIO}' != 'install'    scenario is ${SCENARIO}: the new features are checked on a new install
    ${config} =    Run task    module/${module_id}/get-configuration    {}
    Should Be Equal    ${config['inventory']}    enabled
    Should Be Equal    ${config['inventory_auth']}    client_credentials
    Should Be Equal    ${config['deploy']}    disabled
    ${enrollment} =    Run task    module/${module_id}/get-enrollment    {}
    Should Be True    ${enrollment['inventory_enabled']}
    Should Be Equal    ${enrollment['auth_required']}    client_credentials
    Should Be Equal    ${enrollment['server_url']}    https://${HOST}/
    Should Not Be True    ${enrollment['deploy_plugin']['active']}

Check an enrollment key is created, regenerated and removed
    Skip If    '${SCENARIO}' != 'install'    scenario is ${SCENARIO}: the new features are checked on a new install
    ${key} =    Run task    module/${module_id}/add-enrollment-key    {"name":"ci"}
    Should Be Equal    ${key['name']}    ci
    ${output} =    Run task    module/${module_id}/add-enrollment-key    {"name":"ci"}
    ...    decode_json=${FALSE}    rc_expected=2
    Should Contain    ${output}    key_name_exists
    # The reader role may run get-* actions: a secret shows only at creation or regeneration
    ${enrollment} =    Run task    module/${module_id}/get-enrollment    {}
    ${listed} =    Evaluate    json.dumps($enrollment)    modules=json
    Should Not Contain    ${listed}    ${key['client_secret']}
    ${new} =    Run task    module/${module_id}/regenerate-agent-credentials    {"id":${key['id']}}
    Should Be Equal    ${new['client_id']}    ${key['client_id']}
    Should Not Be Equal    ${new['client_secret']}    ${key['client_secret']}
    Run task    module/${module_id}/remove-enrollment-key    {"id":${key['id']}}
    ${enrollment} =    Run task    module/${module_id}/get-enrollment    {}
    Should Be Empty    ${enrollment['keys']}

Check the agents actions answer
    Skip If    '${SCENARIO}' != 'install'    scenario is ${SCENARIO}: the new features are checked on a new install
    ${agents} =    Run task    module/${module_id}/list-agents    {}
    Should Be Empty    ${agents['agents']}
    ${health} =    Run task    module/${module_id}/get-health    {}
    Should Be True    ${health['running']}
    Should Be True    ${health['inventory_enabled']}

Check deploy installs the GLPI Inventory plugin
    Skip If    '${SCENARIO}' != 'install'    scenario is ${SCENARIO}: the new features are checked on a new install
    Run task    module/${module_id}/configure-module    {${BASE_CONFIG},"deploy":"enabled"}
    ${enrollment} =    Run task    module/${module_id}/get-enrollment    {}
    Should Be True    ${enrollment['deploy_plugin']['active']}
    # Disabling deactivates the plugin, it keeps its packages and tasks
    Run task    module/${module_id}/configure-module    {${BASE_CONFIG},"deploy":"disabled"}
    ${enrollment} =    Run task    module/${module_id}/get-enrollment    {}
    Should Be True    ${enrollment['deploy_plugin']['installed']}
    Should Not Be True    ${enrollment['deploy_plugin']['active']}

Check if glpi works as expected
    # The first start installs the database, so give it more time than a warm start
    Wait Until Keyword Succeeds    30 times    10 seconds    GLPI answers

Fill glpi with data
    ${output} =    GLPI php    ${FILL_DATA}
    &{ids} =    Evaluate    json.loads($output)    modules=json
    Set Suite Variable    ${pcid}    ${ids.computer}
    Set Suite Variable    ${tid}    ${ids.ticket}
    ${data} =    Saved data    ${pcid}    ${tid}
    Set Suite Variable    ${data_before}    ${data}
    ${rc} =    Execute Command    runagent -m ${module_id} podman exec glpi-app sh -c 'echo saved-by-the-ci > /var/glpi/files/ci-update.txt'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${config} =    Run task    module/${module_id}/get-configuration    {}
    Set Suite Variable    ${config_before}    ${config}
    ${image} =    Execute Command    runagent -m ${module_id} printenv GLPI_IMAGE
    Set Suite Variable    ${glpi_image_before}    ${image}

Check the GLPI version and REST API endpoint
    Check GLPI version and REST API

Update glpi to the image under test
    Skip If    '${SCENARIO}' != 'update'    scenario is ${SCENARIO}, nothing to update
    ${rc} =    Execute Command
    ...    api-cli run update-module --data '{"force":true,"module_url":"${IMAGE_URL}","instances":["${module_id}"]}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${image} =    Execute Command    runagent -m ${module_id} printenv IMAGE_URL
    Should Be Equal    ${image}    ${IMAGE_URL}
    # A newer release in the forge than the image under test would downgrade the database schema
    ${glpi_image} =    Execute Command    runagent -m ${module_id} printenv GLPI_IMAGE
    ${newer} =    Evaluate    [int(x) for x in $glpi_image.rsplit(":", 1)[1].split(".")] >= [int(x) for x in $glpi_image_before.rsplit(":", 1)[1].split(".")]
    Should Be True    ${newer}    the stable release runs ${glpi_image_before}, newer than ${glpi_image}
    # The entrypoint migrates the database schema before Apache answers
    Wait Until Keyword Succeeds    60 times    10 seconds    Check GLPI version and REST API
    Wait Until Keyword Succeeds    30 times    5 seconds    GLPI answers

Check the settings survive the update
    Skip If    '${SCENARIO}' != 'update'    scenario is ${SCENARIO}, nothing to update
    ${config} =    Run task    module/${module_id}/get-configuration    {}
    # Only the keys the stable release had: a new release may add settings
    # Robot variables are not visible inside a comprehension body: map() reads them outside it
    ${changed} =    Evaluate    [k for k, old, new in zip($config_before.keys(), $config_before.values(), map($config.get, $config_before)) if old != new]
    Should Be Empty    ${changed}

Check the data is still there
    # Right after the writes in the install scenario, after the update in the other one
    ${data} =    Saved data    ${pcid}    ${tid}
    Should Be Equal    ${data}    ${data_before}
    Should Be Equal    ${data}    ["ci-update-pc","CI-SERIAL-42","ci-update-ticket","Ticket saved by the CI",1,1]
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} podman exec glpi-app cat /var/glpi/files/ci-update.txt
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Be Equal    ${output}    saved-by-the-ci

Check the database schema matches the new release
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} podman exec glpi-app php /var/www/glpi/bin/console db:is_up_to_date
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    The database is up to date

Check the backup carries the agent keys
    Skip If    '${SCENARIO}' != 'install'    scenario is ${SCENARIO}: the new features are checked on a new install
    ${key} =    Run task    module/${module_id}/add-enrollment-key    {"name":"ci-backup"}
    Set Suite Variable    ${backup_key}    ${key}

Check if the NethServer backup saves the instance
    Skip If    '${SCENARIO}' != 'install'    scenario is ${SCENARIO}: the new features are checked on a new install
    # The local backup destination of the node
    ${output}  ${rc} =    Execute Command    api-cli run cluster/list-cluster-backup-endpoints
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${url} =    Evaluate    json.loads($output)["endpoints"][0]["url"]    modules=json
    ${output}  ${rc} =    Execute Command    api-cli run cluster/add-backup-repository --data '{"name":"glpi-test","provider":"cluster","url":"${url}","password":"","parameters":{}}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${repository} =    Evaluate    json.loads($output)["id"]    modules=json
    Set Suite Variable    ${repository}
    ${output}  ${rc} =    Execute Command    api-cli run cluster/add-backup --data '{"name":"glpi-test","repository":"${repository}","schedule":"daily","retention":1,"instances":["${module_id}"],"enabled":true}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${backup_id} =    Evaluate    int($output)
    Set Suite Variable    ${backup_id}
    # module-backup runs module-dump-state, Restic, then module-cleanup-state
    ${rc} =    Execute Command    api-cli run cluster/run-backup --data '{"id":${backup_id}}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    runagent -m ${module_id} test -e glpi.sql
    ...    return_rc=True  return_stdout=False
    Should Not Be Equal As Integers    ${rc}  0
    ${uuid}  ${rc} =    Execute Command    runagent -m ${module_id} printenv MODULE_UUID
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Set Suite Variable    ${backup_path}    glpi/${uuid.strip()}

Check if the instance restores from the backup
    Skip If    '${SCENARIO}' != 'install'    scenario is ${SCENARIO}: the new features are checked on a new install
    ${output}  ${rc} =    Execute Command    api-cli run cluster/restore-module --data '{"repository":"${repository}","path":"${backup_path}","snapshot":"","node":1,"replace":true}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${result} =    Evaluate    json.loads($output)    modules=json
    Should Not Be Equal    ${result}[module_id]    ${module_id}
    Set Suite Variable    ${module_id}    ${result}[module_id]

Check if the restored instance keeps its configuration
    Skip If    '${SCENARIO}' != 'install'    scenario is ${SCENARIO}: the new features are checked on a new install
    ${output}  ${rc} =    Execute Command    api-cli run module/${module_id}/get-configuration
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    &{config} =    Evaluate    json.loads('''${output}''')    modules=json
    Should Be Equal    ${config.host}    ${HOST}
    Should Be Equal    ${config.user_domain}    ${EMPTY}
    Should Not Be True    ${config.ldap_sync}

Check if the restored instance keeps its agent settings
    Skip If    '${SCENARIO}' != 'install'    scenario is ${SCENARIO}: the new features are checked on a new install
    ${enrollment} =    Run task    module/${module_id}/get-enrollment    {}
    ${names} =    Evaluate    [k["name"] for k in $enrollment["keys"]]
    Should Contain    ${names}    ci-backup
    ${config} =    Run task    module/${module_id}/get-configuration    {}
    Should Be Equal    ${config['inventory']}    enabled
    Should Be Equal    ${config['inventory_auth']}    client_credentials
    Should Be Equal    ${config['deploy']}    disabled

Check if the restored instance keeps its data
    Skip If    '${SCENARIO}' != 'install'    scenario is ${SCENARIO}: the new features are checked on a new install
    Wait Until Keyword Succeeds    30 times    10 seconds    GLPI answers
    ${data} =    Saved data    ${pcid}    ${tid}
    Should Be Equal    ${data}    ${data_before}
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} podman exec glpi-app cat /var/glpi/files/ci-update.txt
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Be Equal    ${output}    saved-by-the-ci

Check the database schema is up to date
    Skip If    '${SCENARIO}' != 'install'    scenario is ${SCENARIO}: the new features are checked on a new install
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} podman exec glpi-app php /var/www/glpi/bin/console db:is_up_to_date
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    The database is up to date

Check if the test backup is removed
    Skip If    '${SCENARIO}' != 'install'    scenario is ${SCENARIO}: the new features are checked on a new install
    ${rc} =    Execute Command    api-cli run cluster/remove-backup --data '{"id":${backup_id}}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    api-cli run cluster/remove-backup-repository --data '{"id":"${repository}"}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if glpi is removed correctly
    ${rc} =    Execute Command    remove-module --no-preserve ${module_id}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
