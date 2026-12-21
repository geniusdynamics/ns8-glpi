*** Settings ***
Library    SSHLibrary
Resource    api.resource

*** Variables ***
${HOST}    glpi.example.org
${BASE_CONFIG}    "host":"${HOST}","http2https":true,"lets_encrypt":false,"user_domain":"","ldap_sync":false
# Boots the GLPI kernel in glpi-app, so the tests use its own classes. Single quotes stay out of the PHP code.
${GLPI_PHP}    podman exec glpi-app php -d display_errors=stderr -r 'require "/var/www/glpi/vendor/autoload.php"; (new Glpi\\Kernel\\Kernel())->boot();
# The rows the tests read back, written as the glpi super-admin through GLPI classes like the UI does
${FILL_DATA}    $u = new User(); $u->getFromDBbyName("glpi"); $_SESSION["glpiID"] = $u->getID(); $_SESSION["glpiname"] = "glpi"; $_SESSION["glpiactive_entity"] = 0; $_SESSION["glpiactiveentities"] = [0]; $_SESSION["glpiactiveentities_string"] = chr(39)."0".chr(39); $_SESSION["glpiactiveprofile"] = ["id" => 4, "interface" => "central"]; $pc = new Computer(); $pcid = $pc->add(["name" => "ci-pc", "serial" => "CI-SERIAL-42", "entities_id" => 0]); $t = new Ticket(); $tid = $t->add(["name" => "ci-ticket", "content" => "Ticket saved by the CI", "entities_id" => 0, "_skip_auto_assign" => true, "items_id" => ["Computer" => [$pcid]]]); $f = new ITILFollowup(); $fid = $f->add(["itemtype" => "Ticket", "items_id" => $tid, "content" => "Followup saved by the CI"]); if (!$pcid || !$tid || !$fid) { fwrite(STDERR, "add failed"); exit(1); } echo json_encode(["computer" => $pcid, "ticket" => $tid]);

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

Saved data
    [Arguments]    ${pcid}    ${tid}
    ${output} =    GLPI php    $pc = new Computer(); $pc->getFromDB(${pcid}); $t = new Ticket(); $t->getFromDB(${tid}); echo json_encode([$pc->fields["name"], $pc->fields["serial"], $t->fields["name"], strip_tags(html_entity_decode($t->fields["content"])), countElementsInTable("glpi_items_tickets", ["tickets_id" => ${tid}, "itemtype" => "Computer", "items_id" => ${pcid}]), countElementsInTable("glpi_itilfollowups", ["itemtype" => "Ticket", "items_id" => ${tid}])]);
    RETURN    ${output}

*** Test Cases ***
Check if glpi is installed correctly
    ${output}  ${rc} =    Execute Command    add-module ${IMAGE_URL} 1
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

Check an unknown user domain is refused
    Run task    module/${module_id}/configure-module    {"host":"${HOST}","http2https":true,"lets_encrypt":false,"user_domain":"missing.example.org","ldap_sync":false}
    ...    decode_json=${FALSE}    rc_expected=2
    Should Contain    ${output}    user_domain_not_found

Check the LDAP settings are saved
    # No user domain in the CI cluster: the sync is always off without one
    Run task    module/${module_id}/configure-module    {${BASE_CONFIG},"ldap_sync":true}
    ${config} =    Run task    module/${module_id}/get-configuration    {}
    Should Be Equal    ${config['user_domain']}    ${EMPTY}
    Should Not Be True    ${config['ldap_sync']}
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} systemctl --user is-enabled glpi-ldap-sync.timer
    ...    return_rc=True
    Should Not Be Equal As Integers    ${rc}  0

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
    ${rc} =    Execute Command    runagent -m ${module_id} podman exec glpi-app sh -c 'echo saved-by-the-ci > /var/glpi/files/ci-backup.txt'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if the NethServer backup saves the instance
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
    ${output}  ${rc} =    Execute Command    api-cli run cluster/restore-module --data '{"repository":"${repository}","path":"${backup_path}","snapshot":"","node":1,"replace":true}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${result} =    Evaluate    json.loads($output)    modules=json
    Should Not Be Equal    ${result}[module_id]    ${module_id}
    Set Suite Variable    ${module_id}    ${result}[module_id]

Check if the restored instance keeps its configuration
    ${output}  ${rc} =    Execute Command    api-cli run module/${module_id}/get-configuration
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    &{config} =    Evaluate    json.loads('''${output}''')    modules=json
    Should Be Equal    ${config.host}    ${HOST}

Check if the restored instance keeps its data
    Wait Until Keyword Succeeds    30 times    10 seconds    GLPI answers
    ${data} =    Saved data    ${pcid}    ${tid}
    Should Be Equal    ${data}    ${data_before}
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} podman exec glpi-app cat /var/glpi/files/ci-backup.txt
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Be Equal    ${output}    saved-by-the-ci

Check the database schema is up to date
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} podman exec glpi-app php /var/www/glpi/bin/console db:is_up_to_date
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    The database is up to date

Check if the test backup is removed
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
