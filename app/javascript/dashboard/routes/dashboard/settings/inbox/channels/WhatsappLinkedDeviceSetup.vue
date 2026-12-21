<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import WhatsappLinkedDeviceInboxesAPI from 'dashboard/api/channel/whatsappLinkedDeviceInboxes';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import WhatsappLinkedDeviceScan from './whatsapp/WhatsappLinkedDeviceScan.vue';

const TOTAL_STEPS = 3;
const RISK_STEP = 1;
const NAME_STEP = 2;
const SCAN_STEP = 3;

const { t } = useI18n();
const router = useRouter();
const store = useStore();

const currentStep = ref(RISK_STEP);
const riskAccepted = ref(false);
const inboxName = ref('');
const isCreating = ref(false);
const createdInbox = ref(null);

const apiErrorMessage = error => {
  const backendError = error?.response?.data?.error;
  if (typeof backendError === 'string' && backendError) return backendError;
  return t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.ERRORS.CREATE');
};

const continueFromRisk = () => {
  if (!riskAccepted.value) return;
  currentStep.value = NAME_STEP;
};

const backToRisk = () => {
  currentStep.value = RISK_STEP;
};

const createInbox = async () => {
  const name = inboxName.value.trim();
  if (!name || isCreating.value) return;

  isCreating.value = true;
  try {
    const { data } = await WhatsappLinkedDeviceInboxesAPI.create({ name });
    createdInbox.value = data;
    currentStep.value = SCAN_STEP;
  } catch (error) {
    useAlert(apiErrorMessage(error));
  } finally {
    isCreating.value = false;
  }
};

const finishSetup = async () => {
  if (!createdInbox.value?.id) return;
  await store.dispatch('inboxes/get');
  router.replace({
    name: 'settings_inbox_show',
    params: { inboxId: createdInbox.value.id },
  });
};
</script>

<template>
  <div class="mx-auto flex w-full max-w-3xl flex-col gap-6">
    <div>
      <h1 class="text-heading-1 text-n-slate-12">
        {{ t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SETUP.TITLE') }}
      </h1>
      <p class="mt-1 text-body-main text-n-slate-11">
        {{ t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SETUP.DESCRIPTION') }}
      </p>
    </div>

    <div class="rounded-2xl border border-n-weak bg-n-surface-2 p-5">
      <div class="flex justify-end">
        <div class="grid w-24 grid-cols-3 gap-1.5">
          <div
            v-for="step in TOTAL_STEPS"
            :key="step"
            class="h-1.5 rounded-full"
            :class="step <= currentStep ? 'bg-n-brand' : 'bg-n-slate-3'"
          />
        </div>
      </div>

      <section
        v-if="currentStep === RISK_STEP"
        class="mt-4 flex flex-col gap-5"
      >
        <div>
          <h2 class="text-heading-2 text-n-slate-12">
            {{ t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.RISK.TITLE') }}
          </h2>
        </div>

        <Banner color="amber">
          <div class="flex items-start gap-3 text-start">
            <Icon
              icon="i-lucide-triangle-alert"
              class="flex-shrink-0 size-4 mt-0.5"
            />
            <span>
              {{
                t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.RISK.DESCRIPTION')
              }}
            </span>
          </div>
        </Banner>

        <label class="flex items-start gap-2 text-sm text-n-slate-12">
          <input v-model="riskAccepted" type="checkbox" class="mt-0.5" />
          <span>
            {{
              t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.RISK.ACKNOWLEDGEMENT')
            }}
          </span>
        </label>

        <div class="flex items-center justify-end border-t border-n-weak pt-5">
          <Button
            :label="
              t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.ACTIONS.CONTINUE')
            "
            :disabled="!riskAccepted"
            @click="continueFromRisk"
          />
        </div>
      </section>

      <section
        v-else-if="currentStep === NAME_STEP"
        class="mt-4 flex flex-col gap-5"
      >
        <div>
          <h2 class="text-heading-2 text-n-slate-12">
            {{ t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.NAME.TITLE') }}
          </h2>
          <p class="mt-2 max-w-2xl text-body-main text-n-slate-11">
            {{ t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.NAME.DESCRIPTION') }}
          </p>
        </div>

        <Input
          v-model="inboxName"
          :label="t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.NAME.LABEL')"
          :placeholder="
            t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.NAME.PLACEHOLDER')
          "
        />

        <div
          class="flex items-center justify-between border-t border-n-weak pt-5"
        >
          <Button
            :label="t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.ACTIONS.BACK')"
            variant="outline"
            color="slate"
            @click="backToRisk"
          />
          <Button
            :label="t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.ACTIONS.CREATE')"
            :is-loading="isCreating"
            :disabled="isCreating || !inboxName.trim()"
            @click="createInbox"
          />
        </div>
      </section>

      <section v-else class="mt-4">
        <WhatsappLinkedDeviceScan
          v-if="createdInbox"
          :inbox-id="createdInbox.id"
          :initial-connection="createdInbox"
          @finish="finishSetup"
        />
      </section>
    </div>
  </div>
</template>
