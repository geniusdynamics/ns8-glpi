<!--
  Copyright (C) 2022 Nethesis S.r.l.
  SPDX-License-Identifier: GPL-3.0-or-later
-->
<template>
  <cv-grid fullWidth>
    <cv-row>
      <cv-column class="page-title">
        <h2>{{ $t("settings.title") }}</h2>
      </cv-column>
    </cv-row>
    <cv-row v-if="error.getConfiguration">
      <cv-column>
        <NsInlineNotification
          kind="error"
          :title="$t('action.get-configuration')"
          :description="error.getConfiguration"
          :showCloseButton="false"
        />
      </cv-column>
    </cv-row>
    <cv-row>
      <cv-column>
        <cv-tile light>
          <cv-form @submit.prevent="configureModule">
            <cv-text-input
              :label="$t('settings.glpi_fqdn')"
              placeholder="glpi.example.org"
              v-model.trim="host"
              class="mg-bottom"
              :invalid-message="$t(error.host)"
              :disabled="loading.getConfiguration || loading.configureModule"
              ref="host"
            >
            </cv-text-input>
            <cv-toggle
              value="letsEncrypt"
              :label="$t('settings.lets_encrypt')"
              v-model="isLetsEncryptEnabled"
              :disabled="loading.getConfiguration || loading.configureModule"
              class="mg-bottom"
            >
              <template slot="text-left">{{
                $t("settings.disabled")
              }}</template>
              <template slot="text-right">{{
                $t("settings.enabled")
              }}</template>
            </cv-toggle>
            <cv-toggle
              value="httpToHttps"
              :label="$t('settings.http_to_https')"
              v-model="isHttpToHttpsEnabled"
              :disabled="loading.getConfiguration || loading.configureModule"
              class="mg-bottom"
            >
              <template slot="text-left">{{
                $t("settings.disabled")
              }}</template>
              <template slot="text-right">{{
                $t("settings.enabled")
              }}</template>
            </cv-toggle>
              <!-- advanced options -->
            <cv-accordion ref="accordion" class="maxwidth mg-bottom">
              <cv-accordion-item :open="toggleAccordion[0]">
                <template slot="title">{{ $t("settings.advanced") }}</template>
                <template slot="content">
                </template>
              </cv-accordion-item>
            </cv-accordion>
            <!-- domain users -->
            <h4 class="mg-bottom">{{ $t("settings.authentication") }}</h4>
            <p class="mg-bottom maxwidth">
              {{ $t("settings.authentication_description") }}
            </p>
            <NsInlineNotification
              v-if="!loading.getConfiguration && !userDomains.length"
              kind="info"
              :title="$t('settings.no_user_domain_title')"
              :description="$t('settings.no_user_domain_description')"
              :showCloseButton="false"
              class="maxwidth mg-bottom"
            />
            <template v-else>
              <div class="mg-bottom">
                <NsToggle
                  value="ldapEnabled"
                  :label="$t('settings.ldap_authentication')"
                  v-model="isLdapEnabled"
                  :disabled="loading.getConfiguration || loading.configureModule"
                >
                  <template slot="text-left">{{
                    $t("settings.disabled")
                  }}</template>
                  <template slot="text-right">{{
                    $t("settings.enabled")
                  }}</template>
                </NsToggle>
                <div class="bx--form__helper-text">
                  {{ $t("settings.ldap_authentication_helper") }}
                </div>
              </div>
              <template v-if="isLdapEnabled">
                <NsComboBox
                  v-model="userDomain"
                  :title="$t('settings.user_domain')"
                  :label="$t('settings.choose_user_domain')"
                  :options="userDomains"
                  :autoFilter="true"
                  :autoHighlight="true"
                  :invalid-message="$t(error.user_domain)"
                  :helper-text="$t('settings.user_domain_helper')"
                  :disabled="loading.getConfiguration || loading.configureModule"
                  class="mg-bottom maxwidth"
                  ref="user_domain"
                />
                <div class="mg-bottom">
                  <NsToggle
                    value="ldapSync"
                    :label="$t('settings.ldap_sync')"
                    v-model="isLdapSyncEnabled"
                    :disabled="loading.getConfiguration || loading.configureModule"
                  >
                    <template slot="text-left">{{
                      $t("settings.disabled")
                    }}</template>
                    <template slot="text-right">{{
                      $t("settings.enabled")
                    }}</template>
                  </NsToggle>
                  <div class="bx--form__helper-text">
                    {{ $t("settings.ldap_sync_helper") }}
                  </div>
                </div>
              </template>
            </template>
            <!-- agents -->
            <h4 class="mg-bottom">{{ $t("settings.agents") }}</h4>
            <p class="mg-bottom maxwidth">{{ $t("settings.agents_description") }}</p>
            <fieldset class="mg-bottom">
              <legend class="bx--label">{{ $t("settings.inventory") }}</legend>
              <cv-radio-group>
                <cv-radio-button
                  v-for="state in ['enabled', 'disabled', 'unmanaged']"
                  :key="'inventory-' + state"
                  name="inventory"
                  :label="radioLabel(state)"
                  :value="state"
                  v-model="inventory"
                  :disabled="loading.getConfiguration || loading.configureModule"
                />
              </cv-radio-group>
              <div class="bx--form__helper-text">
                {{ $t("settings.inventory_helper_" + inventory) }}
              </div>
            </fieldset>
            <template v-if="inventory === 'enabled'">
              <cv-select
                v-model="inventoryAuth"
                :label="$t('settings.inventory_auth')"
                :helper-text="$t('settings.inventory_auth_helper_' + inventoryAuth)"
                :disabled="loading.getConfiguration || loading.configureModule"
                class="mg-bottom maxwidth"
              >
                <cv-select-option
                  v-for="auth in ['client_credentials', 'basic_auth', 'none']"
                  :key="'auth-' + auth"
                  :value="auth"
                  >{{ $t("settings.inventory_auth_option_" + auth) }}
                </cv-select-option>
              </cv-select>
              <NsInlineNotification
                v-if="inventoryAuth === 'none'"
                kind="warning"
                :title="$t('settings.inventory_auth_none_title')"
                :description="$t('settings.inventory_auth_none_description')"
                :showCloseButton="false"
                class="maxwidth mg-bottom"
              />
            </template>
            <fieldset class="mg-bottom">
              <legend class="bx--label">{{ $t("settings.deploy") }}</legend>
              <cv-radio-group>
                <cv-radio-button
                  v-for="state in ['enabled', 'disabled', 'unmanaged']"
                  :key="'deploy-' + state"
                  name="deploy"
                  :label="radioLabel(state)"
                  :value="state"
                  v-model="deploy"
                  :disabled="
                    loading.getConfiguration ||
                    loading.configureModule ||
                    (state === 'enabled' && !!deployBlockedReason)
                  "
                />
              </cv-radio-group>
              <div class="bx--form__helper-text">
                {{
                  deployBlockedReason
                    ? $t("settings." + deployBlockedReason)
                    : $t("settings.deploy_helper_" + deploy)
                }}
              </div>
            </fieldset>
            <NsInlineNotification
              v-if="deploy === 'enabled'"
              kind="warning"
              :title="$t('settings.deploy_enabled_title')"
              :description="$t('settings.deploy_enabled_warning')"
              :showCloseButton="false"
              class="maxwidth mg-bottom"
            />
            <cv-row v-if="error.configureModule">
              <cv-column>
                <NsInlineNotification
                  kind="error"
                  :title="$t('action.configure-module')"
                  :description="error.configureModule"
                  :showCloseButton="false"
                />
              </cv-column>
            </cv-row>
            <NsButton
              kind="primary"
              :icon="Save20"
              :loading="loading.configureModule"
              :disabled="loading.getConfiguration || loading.configureModule"
              >{{ $t("settings.save") }}</NsButton
            >
          </cv-form>
        </cv-tile>
      </cv-column>
    </cv-row>
  </cv-grid>
</template>

<script>
import to from "await-to-js";
import { mapState } from "vuex";
import {
  QueryParamService,
  UtilService,
  TaskService,
  IconService,
  PageTitleService,
} from "@nethserver/ns8-ui-lib";

export default {
  name: "Settings",
  mixins: [
    TaskService,
    IconService,
    UtilService,
    QueryParamService,
    PageTitleService,
  ],
  pageTitle() {
    return this.$t("settings.title") + " - " + this.appName;
  },
  data() {
    return {
      q: {
        page: "settings",
      },
      urlCheckInterval: null,
      host: "",
      isLetsEncryptEnabled: false,
      isHttpToHttpsEnabled: true,
      userDomain: "",
      userDomains: [],
      isLdapEnabled: false,
      isLdapSyncEnabled: false,
      inventory: "unmanaged",
      inventoryAuth: "client_credentials",
      deploy: "unmanaged",
      loading: {
        getConfiguration: false,
        configureModule: false,
      },
      error: {
        getConfiguration: "",
        configureModule: "",
        host: "",
        lets_encrypt: "",
        http2https: "",
        user_domain: "",
      },
    };
  },
  computed: {
    ...mapState(["instanceName", "core", "appName"]),
    // the backend refuses deploy without inventory or authentication; unmanaged inventory is checked there
    deployBlockedReason() {
      if (this.inventory === "disabled") {
        return "deploy_requires_inventory";
      }
      if (this.inventory === "enabled" && this.inventoryAuth === "none") {
        return "deploy_requires_authentication";
      }
      return "";
    },
  },
  watch: {
    deployBlockedReason(reason) {
      if (reason && this.deploy === "enabled") {
        this.deploy = "disabled";
      }
    },
  },
  created() {
    this.getConfiguration();
  },
  beforeRouteEnter(to, from, next) {
    next((vm) => {
      vm.watchQueryData(vm);
      vm.urlCheckInterval = vm.initUrlBindingForApp(vm, vm.q.page);
    });
  },
  beforeRouteLeave(to, from, next) {
    clearInterval(this.urlCheckInterval);
    next();
  },
  methods: {
    async getConfiguration() {
      this.loading.getConfiguration = true;
      this.error.getConfiguration = "";
      const taskAction = "get-configuration";
      const eventId = this.getUuid();

      // register to task error
      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        this.getConfigurationAborted
      );

      // register to task completion
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        this.getConfigurationCompleted
      );

      const res = await to(
        this.createModuleTaskForApp(this.instanceName, {
          action: taskAction,
          extra: {
            title: this.$t("action." + taskAction),
            isNotificationHidden: true,
            eventId,
          },
        })
      );
      const err = res[0];

      if (err) {
        console.error(`error creating task ${taskAction}`, err);
        this.error.getConfiguration = this.getErrorMessage(err);
        this.loading.getConfiguration = false;
        return;
      }
    },
    getConfigurationAborted(taskResult, taskContext) {
      console.error(`${taskContext.action} aborted`, taskResult);
      this.error.getConfiguration = this.$t("error.generic_error");
      this.loading.getConfiguration = false;
    },
    getConfigurationCompleted(taskContext, taskResult) {
      const config = taskResult.output;
      this.host = config.host;
      this.isLetsEncryptEnabled = config.lets_encrypt;
      this.isHttpToHttpsEnabled = config.http2https;
      this.userDomains = config.user_domains_list;
      // a deleted domain would block every save, show it as disabled
      const hasDomain = this.userDomains.includes(config.user_domain);
      this.isLdapEnabled = hasDomain;
      this.userDomain = hasDomain ? config.user_domain : "";
      this.isLdapSyncEnabled = hasDomain ? config.ldap_sync : true;
      this.inventory = config.inventory;
      this.inventoryAuth = config.inventory_auth;
      this.deploy = config.deploy;

      this.loading.getConfiguration = false;
      this.focusElement("host");
    },
    radioLabel(state) {
      return state === "unmanaged"
        ? this.$t("settings.managed_in_glpi")
        : this.$t("settings." + state);
    },
    validateConfigureModule() {
      this.clearErrors(this);

      let isValidationOk = true;
      if (!this.host) {
        this.error.host = "common.required";

        if (isValidationOk) {
          this.focusElement("host");
        }
        isValidationOk = false;
      }
      if (this.isLdapEnabled && !this.userDomain) {
        this.error.user_domain = "common.required";

        if (isValidationOk) {
          this.focusElement("user_domain");
        }
        isValidationOk = false;
      }
      return isValidationOk;
    },
    configureModuleValidationFailed(validationErrors) {
      this.loading.configureModule = false;
      let focusAlreadySet = false;

      for (const validationError of validationErrors) {
        const param = validationError.parameter;
        // set i18n error message
        this.error[param] = this.$t("settings." + validationError.error);

        if (!focusAlreadySet) {
          this.focusElement(param);
          focusAlreadySet = true;
        }
      }
    },
    async configureModule() {
      this.error.test_imap = false;
      this.error.test_smtp = false;
      const isValidationOk = this.validateConfigureModule();
      if (!isValidationOk) {
        return;
      }

      this.loading.configureModule = true;
      const taskAction = "configure-module";
      const eventId = this.getUuid();

      // register to task error
      this.core.$root.$once(
        `${taskAction}-aborted-${eventId}`,
        this.configureModuleAborted
      );

      // register to task validation
      this.core.$root.$once(
        `${taskAction}-validation-failed-${eventId}`,
        this.configureModuleValidationFailed
      );

      // register to task completion
      this.core.$root.$once(
        `${taskAction}-completed-${eventId}`,
        this.configureModuleCompleted
      );
      const res = await to(
        this.createModuleTaskForApp(this.instanceName, {
          action: taskAction,
          data: {
            host: this.host,
            lets_encrypt: this.isLetsEncryptEnabled,
            http2https: this.isHttpToHttpsEnabled,
            user_domain: this.isLdapEnabled ? this.userDomain : "",
            ldap_sync: this.isLdapEnabled && this.isLdapSyncEnabled,
            inventory: this.inventory,
            inventory_auth: this.inventoryAuth,
            deploy: this.deploy,
          },
          extra: {
            title: this.$t("settings.instance_configuration", {
              instance: this.instanceName,
            }),
            description: this.$t("settings.configuring"),
            eventId,
          },
        })
      );
      const err = res[0];

      if (err) {
        console.error(`error creating task ${taskAction}`, err);
        this.error.configureModule = this.getErrorMessage(err);
        this.loading.configureModule = false;
        return;
      }
    },
    configureModuleAborted(taskResult, taskContext) {
      console.error(`${taskContext.action} aborted`, taskResult);
      this.error.configureModule = this.$t("error.generic_error");
      this.loading.configureModule = false;
    },
    configureModuleCompleted() {
      this.loading.configureModule = false;

      // reload configuration
      this.getConfiguration();
    },
  },
};
</script>

<style scoped lang="scss">
@import "../styles/carbon-utils";
.mg-bottom {
  margin-bottom: $spacing-06;
}

.maxwidth {
  max-width: 38rem;
}
</style>