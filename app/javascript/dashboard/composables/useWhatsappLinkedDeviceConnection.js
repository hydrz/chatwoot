import { computed, getCurrentScope, onScopeDispose, ref, toValue } from 'vue';
import WhatsappLinkedDeviceInboxesAPI from 'dashboard/api/channel/whatsappLinkedDeviceInboxes';

export const LINKED_DEVICE_POLL_INTERVAL = 3000;
export const LINKED_DEVICE_POLL_TIMEOUT = 120000;

const MAX_POLL_ATTEMPTS =
  LINKED_DEVICE_POLL_TIMEOUT / LINKED_DEVICE_POLL_INTERVAL;
const OPEN_STATE = 'open';
const DISCONNECTED_STATE = 'disconnected';
const EXPIRED_STATES = ['expired', 'qr_expired'];

const isExpiredState = state => EXPIRED_STATES.includes(state);

export const useWhatsappLinkedDeviceConnection = inboxId => {
  const state = ref('');
  const phoneNumber = ref('');
  const qrBase64 = ref('');
  const isPolling = ref(false);
  const isReconnecting = ref(false);
  const isFetchingConnection = ref(false);
  const needsRefresh = ref(false);

  let timerId = null;
  let pollAttempts = 0;
  let pollGeneration = 0;
  let isDisposed = false;

  const isConnected = computed(() => state.value === OPEN_STATE);
  const isDisconnected = computed(
    () =>
      !state.value ||
      state.value === DISCONNECTED_STATE ||
      isExpiredState(state.value)
  );
  const isConnecting = computed(
    () => !isConnected.value && !isDisconnected.value
  );
  const connectionStatus = computed(() => {
    if (isConnected.value) return 'connected';
    if (isConnecting.value) return 'connecting';
    return 'disconnected';
  });

  const getInboxId = () => toValue(inboxId);

  const applyConnection = data => {
    if (!data) return;
    state.value = data.state || '';
    phoneNumber.value = data.phone_number || '';
    qrBase64.value = data.qr_base64 || '';
    if (isConnected.value) needsRefresh.value = false;
  };

  const stopPolling = () => {
    pollGeneration += 1;
    if (timerId) {
      clearTimeout(timerId);
      timerId = null;
    }
    isPolling.value = false;
  };

  const pollConnection = async () => {
    const generation = pollGeneration;
    timerId = null;
    const currentInboxId = getInboxId();
    if (!currentInboxId) {
      stopPolling();
      return;
    }

    try {
      const { data } =
        await WhatsappLinkedDeviceInboxesAPI.getConnection(currentInboxId);
      if (generation !== pollGeneration) return;

      applyConnection(data);
      if (isConnected.value) {
        needsRefresh.value = false;
        stopPolling();
        return;
      }
      if (isExpiredState(state.value)) {
        needsRefresh.value = true;
        stopPolling();
        return;
      }
    } catch {
      // Keep polling through transient failures until the timeout is reached.
    }

    if (generation !== pollGeneration) return;

    pollAttempts += 1;
    if (pollAttempts >= MAX_POLL_ATTEMPTS) {
      needsRefresh.value = true;
      stopPolling();
      return;
    }

    if (isPolling.value) {
      timerId = setTimeout(pollConnection, LINKED_DEVICE_POLL_INTERVAL);
    }
  };

  const startPolling = () => {
    stopPolling();
    if (isDisposed || !getInboxId() || isConnected.value) return;
    if (isExpiredState(state.value)) {
      needsRefresh.value = true;
      return;
    }

    pollAttempts = 0;
    needsRefresh.value = false;
    isPolling.value = true;
    timerId = setTimeout(pollConnection, LINKED_DEVICE_POLL_INTERVAL);
  };

  const fetchConnection = async () => {
    const currentInboxId = getInboxId();
    if (!currentInboxId) return null;

    isFetchingConnection.value = true;
    try {
      const { data } =
        await WhatsappLinkedDeviceInboxesAPI.getConnection(currentInboxId);
      applyConnection(data);
      return data;
    } finally {
      isFetchingConnection.value = false;
    }
  };

  const reconnect = async () => {
    stopPolling();
    isReconnecting.value = true;
    try {
      const { data } =
        await WhatsappLinkedDeviceInboxesAPI.reconnect(getInboxId());
      if (isDisposed) return data;
      applyConnection(data);
      startPolling();
      return data;
    } finally {
      isReconnecting.value = false;
    }
  };

  const disconnect = async () => {
    const { data } =
      await WhatsappLinkedDeviceInboxesAPI.disconnect(getInboxId());
    stopPolling();
    state.value = data?.state || DISCONNECTED_STATE;
    phoneNumber.value = '';
    qrBase64.value = '';
    needsRefresh.value = false;
    return data;
  };

  const dispose = () => {
    isDisposed = true;
    stopPolling();
  };

  if (getCurrentScope()) onScopeDispose(dispose);

  return {
    state,
    phoneNumber,
    qrBase64,
    isConnected,
    isConnecting,
    isDisconnected,
    connectionStatus,
    isPolling,
    isReconnecting,
    isFetchingConnection,
    needsRefresh,
    applyConnection,
    fetchConnection,
    reconnect,
    disconnect,
    startPolling,
    stopPolling,
  };
};
