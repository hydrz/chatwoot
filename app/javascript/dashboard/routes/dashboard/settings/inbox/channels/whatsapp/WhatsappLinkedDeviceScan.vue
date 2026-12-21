<script setup>
import { onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useWhatsappLinkedDeviceConnection } from 'dashboard/composables/useWhatsappLinkedDeviceConnection';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

const props = defineProps({
  inboxId: {
    type: [Number, String],
    required: true,
  },
  initialConnection: {
    type: Object,
    default: () => ({}),
  },
});

const emit = defineEmits(['finish']);

const { t } = useI18n();
const {
  qrBase64,
  phoneNumber,
  isConnected,
  needsRefresh,
  isReconnecting,
  applyConnection,
  reconnect,
  startPolling,
} = useWhatsappLinkedDeviceConnection(() => props.inboxId);

applyConnection(props.initialConnection);

const apiErrorMessage = error => {
  const backendError = error?.response?.data?.error;
  if (typeof backendError === 'string' && backendError) return backendError;
  return t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.ERRORS.REFRESH_QR');
};

const refreshQr = async () => {
  try {
    await reconnect();
  } catch (error) {
    useAlert(apiErrorMessage(error));
  }
};

onMounted(() => {
  if (!isConnected.value) startPolling();
});
</script>

<template>
  <div class="flex flex-col gap-5">
    <template v-if="isConnected">
      <div>
        <h2 class="text-heading-2 text-n-slate-12">
          {{ t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SCAN.SUCCESS_TITLE') }}
        </h2>
      </div>

      <Banner color="teal">
        <div class="flex items-center gap-2 font-medium">
          <Icon icon="i-lucide-badge-check" />
          {{
            t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SCAN.SUCCESS_MESSAGE')
          }}
        </div>
      </Banner>

      <p
        v-if="phoneNumber"
        data-testid="linked-device-connected-number"
        class="text-body-main text-n-slate-12"
      >
        {{
          t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SCAN.CONNECTED_NUMBER', {
            number: phoneNumber,
          })
        }}
      </p>

      <div class="flex justify-end border-t border-n-weak pt-5">
        <Button
          :label="t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.ACTIONS.FINISH')"
          @click="emit('finish')"
        />
      </div>
    </template>

    <template v-else>
      <div>
        <h2 class="text-heading-2 text-n-slate-12">
          {{ t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SCAN.TITLE') }}
        </h2>
        <p class="mt-2 max-w-2xl text-body-main text-n-slate-11">
          {{ t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SCAN.INSTRUCTION') }}
        </p>
      </div>

      <div v-if="qrBase64" class="flex justify-center">
        <div
          class="rounded-xl border border-n-weak bg-white p-3 shadow-sm outline outline-1 outline-n-strong"
        >
          <img
            :src="qrBase64"
            :alt="t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SCAN.QR_ALT')"
            data-testid="linked-device-qr"
            class="size-48 rounded-lg"
          />
        </div>
      </div>

      <p
        v-if="needsRefresh"
        class="text-sm text-n-amber-11"
        data-testid="linked-device-qr-expired"
      >
        {{ t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SCAN.QR_EXPIRED') }}
      </p>

      <div v-if="needsRefresh || !qrBase64" class="flex justify-center">
        <Button
          :label="t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SCAN.REFRESH_QR')"
          :is-loading="isReconnecting"
          :disabled="isReconnecting"
          @click="refreshQr"
        />
      </div>
    </template>
  </div>
</template>
