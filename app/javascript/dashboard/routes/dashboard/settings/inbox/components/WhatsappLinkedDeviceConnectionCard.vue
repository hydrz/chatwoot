<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useWhatsappLinkedDeviceConnection } from 'dashboard/composables/useWhatsappLinkedDeviceConnection';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Label from 'dashboard/components-next/label/Label.vue';

const props = defineProps({
  inbox: {
    type: Object,
    required: true,
  },
});

const { t } = useI18n();
const dialogRef = ref(null);
const showQrSection = ref(false);
const isDisconnecting = ref(false);

const {
  phoneNumber,
  qrBase64,
  connectionStatus,
  isConnected,
  isReconnecting,
  needsRefresh,
  fetchConnection,
  reconnect,
  disconnect,
} = useWhatsappLinkedDeviceConnection(() => props.inbox.id);

const STATUS_COLORS = {
  connected: 'teal',
  connecting: 'amber',
  disconnected: 'slate',
};

const statusLabel = computed(() => {
  if (connectionStatus.value === 'connected') {
    return t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.STATUS.CONNECTED');
  }
  if (connectionStatus.value === 'connecting') {
    return t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.STATUS.CONNECTING');
  }
  return t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.STATUS.DISCONNECTED');
});

const statusColor = computed(() => STATUS_COLORS[connectionStatus.value]);

const apiErrorMessage = (error, fallbackMessage) => {
  const backendError = error?.response?.data?.error;
  if (typeof backendError === 'string' && backendError) return backendError;
  return fallbackMessage;
};

const loadConnection = async () => {
  try {
    await fetchConnection();
  } catch (error) {
    useAlert(
      apiErrorMessage(
        error,
        t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.CONNECTION_CARD.LOAD_ERROR')
      )
    );
  }
};

const refreshQr = async () => {
  showQrSection.value = true;
  try {
    await reconnect();
  } catch (error) {
    showQrSection.value = false;
    useAlert(
      apiErrorMessage(
        error,
        t(
          'SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.CONNECTION_CARD.RECONNECT_ERROR'
        )
      )
    );
  }
};

const confirmDisconnect = async () => {
  isDisconnecting.value = true;
  try {
    await disconnect();
    showQrSection.value = false;
    dialogRef.value?.close();
    useAlert(
      t(
        'SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.CONNECTION_CARD.DISCONNECT_SUCCESS'
      )
    );
  } catch (error) {
    useAlert(
      apiErrorMessage(
        error,
        t(
          'SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.CONNECTION_CARD.DISCONNECT_ERROR'
        )
      )
    );
  } finally {
    isDisconnecting.value = false;
  }
};

onMounted(loadConnection);
</script>

<template>
  <div
    class="flex flex-col gap-4 rounded-2xl border border-n-weak bg-n-surface-2 p-5"
    data-testid="linked-device-connection-card"
  >
    <div class="flex flex-wrap items-start justify-between gap-4">
      <div class="flex min-w-0 flex-col gap-2">
        <h3 class="text-heading-3 text-n-slate-12">
          {{
            t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.CONNECTION_CARD.TITLE')
          }}
        </h3>
        <div class="flex flex-wrap items-center gap-3">
          <Label
            :label="statusLabel"
            :color="statusColor"
            data-testid="linked-device-status"
          />
          <span
            v-if="isConnected && phoneNumber"
            data-testid="linked-device-phone-number"
            class="text-sm text-n-slate-11"
          >
            {{
              t(
                'SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.CONNECTION_CARD.CONNECTED_NUMBER',
                { number: phoneNumber }
              )
            }}
          </span>
        </div>
      </div>

      <div class="flex flex-wrap items-center gap-2">
        <Button
          :label="
            t(
              'SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.CONNECTION_CARD.RECONNECT'
            )
          "
          variant="outline"
          color="slate"
          :is-loading="isReconnecting"
          :disabled="isReconnecting || isDisconnecting"
          data-testid="linked-device-reconnect"
          @click="refreshQr"
        />
        <Button
          :label="
            t(
              'SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.CONNECTION_CARD.DISCONNECT'
            )
          "
          variant="outline"
          color="ruby"
          :disabled="isReconnecting || isDisconnecting"
          data-testid="linked-device-disconnect"
          @click="dialogRef?.open()"
        />
      </div>
    </div>

    <div
      v-if="showQrSection"
      class="flex flex-col gap-4 border-t border-n-weak pt-4"
    >
      <template v-if="isConnected">
        <Banner color="teal">
          {{
            t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SCAN.SUCCESS_MESSAGE')
          }}
        </Banner>
      </template>

      <template v-else>
        <p class="text-sm text-n-slate-11">
          {{ t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SCAN.INSTRUCTION') }}
        </p>

        <div v-if="qrBase64" class="flex justify-center">
          <div
            class="rounded-xl border border-n-weak bg-white p-3 shadow-sm outline outline-1 outline-n-strong"
          >
            <img
              :src="qrBase64"
              :alt="t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SCAN.QR_ALT')"
              data-testid="linked-device-card-qr"
              class="size-48 rounded-lg"
            />
          </div>
        </div>

        <p
          v-if="needsRefresh"
          class="text-sm text-n-amber-11"
          data-testid="linked-device-card-qr-expired"
        >
          {{ t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SCAN.QR_EXPIRED') }}
        </p>

        <div v-if="needsRefresh || !qrBase64" class="flex justify-center">
          <Button
            :label="
              t('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SCAN.REFRESH_QR')
            "
            :is-loading="isReconnecting"
            :disabled="isReconnecting"
            data-testid="linked-device-refresh-qr"
            @click="refreshQr"
          />
        </div>
      </template>
    </div>
  </div>

  <Dialog
    ref="dialogRef"
    type="alert"
    :title="
      t(
        'SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.CONNECTION_CARD.DISCONNECT_CONFIRM.TITLE'
      )
    "
    :description="
      t(
        'SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.CONNECTION_CARD.DISCONNECT_CONFIRM.DESCRIPTION'
      )
    "
    :confirm-button-label="
      t(
        'SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.CONNECTION_CARD.DISCONNECT_CONFIRM.CONFIRM'
      )
    "
    :cancel-button-label="
      t(
        'SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.CONNECTION_CARD.DISCONNECT_CONFIRM.CANCEL'
      )
    "
    :is-loading="isDisconnecting"
    @confirm="confirmDisconnect"
  />
</template>
