import { mount } from '@vue/test-utils';
import { nextTick } from 'vue';
import {
  LINKED_DEVICE_POLL_INTERVAL,
  LINKED_DEVICE_POLL_TIMEOUT,
} from 'dashboard/composables/useWhatsappLinkedDeviceConnection';
import WhatsappLinkedDeviceScan from '../WhatsappLinkedDeviceScan.vue';

const api = vi.hoisted(() => ({
  getConnection: vi.fn(),
  reconnect: vi.fn(),
}));

vi.mock('dashboard/api/channel/whatsappLinkedDeviceInboxes', () => ({
  default: api,
}));

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params?.number ? `${key}:${params.number}` : key),
  }),
}));

const INBOX_ID = 42;

const mountScan = initialConnection =>
  mount(WhatsappLinkedDeviceScan, {
    props: {
      inboxId: INBOX_ID,
      initialConnection,
    },
  });

describe('WhatsappLinkedDeviceScan', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    api.getConnection.mockReset();
    api.reconnect.mockReset();
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it('polls the connection and enters the success state once it is open', async () => {
    api.getConnection
      .mockResolvedValueOnce({
        data: {
          state: 'connecting',
          qr_base64: 'qr-code-2',
          phone_number: null,
        },
      })
      .mockResolvedValueOnce({
        data: {
          state: 'open',
          qr_base64: null,
          phone_number: '+15551234567',
        },
      });

    const wrapper = mountScan({
      state: 'connecting',
      qr_base64: 'qr-code-1',
    });

    expect(
      wrapper.get('[data-testid="linked-device-qr"]').attributes('src')
    ).toBe('qr-code-1');

    await vi.advanceTimersByTimeAsync(LINKED_DEVICE_POLL_INTERVAL);
    await nextTick();
    expect(api.getConnection).toHaveBeenCalledTimes(1);
    expect(api.getConnection).toHaveBeenCalledWith(INBOX_ID);
    expect(
      wrapper.get('[data-testid="linked-device-qr"]').attributes('src')
    ).toBe('qr-code-2');

    await vi.advanceTimersByTimeAsync(LINKED_DEVICE_POLL_INTERVAL);
    await nextTick();
    expect(api.getConnection).toHaveBeenCalledTimes(2);
    expect(wrapper.text()).toContain(
      'SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.SCAN.SUCCESS_TITLE'
    );
    expect(wrapper.text()).toContain('+15551234567');

    await vi.advanceTimersByTimeAsync(LINKED_DEVICE_POLL_INTERVAL * 3);
    expect(api.getConnection).toHaveBeenCalledTimes(2);

    await wrapper.get('button').trigger('click');
    expect(wrapper.emitted('finish')).toHaveLength(1);
  });

  it('clears the polling timer when unmounted', async () => {
    api.getConnection.mockResolvedValue({
      data: { state: 'connecting', qr_base64: 'qr-code' },
    });

    const wrapper = mountScan({
      state: 'connecting',
      qr_base64: 'qr-code',
    });

    await vi.advanceTimersByTimeAsync(LINKED_DEVICE_POLL_INTERVAL);
    expect(api.getConnection).toHaveBeenCalledTimes(1);

    wrapper.unmount();
    await vi.advanceTimersByTimeAsync(LINKED_DEVICE_POLL_INTERVAL * 3);
    expect(api.getConnection).toHaveBeenCalledTimes(1);
  });

  it('offers a refresh button when the QR code expires', async () => {
    api.getConnection.mockResolvedValue({
      data: { state: 'expired', qr_base64: null, phone_number: null },
    });
    api.reconnect.mockResolvedValue({
      data: {
        state: 'connecting',
        qr_base64: 'qr-code-new',
        phone_number: null,
      },
    });

    const wrapper = mountScan({
      state: 'connecting',
      qr_base64: 'qr-code-old',
    });

    await vi.advanceTimersByTimeAsync(LINKED_DEVICE_POLL_INTERVAL);
    await nextTick();

    expect(
      wrapper.find('[data-testid="linked-device-qr-expired"]').exists()
    ).toBe(true);

    await wrapper.get('button').trigger('click');
    await nextTick();
    await Promise.resolve();

    expect(api.reconnect).toHaveBeenCalledWith(INBOX_ID);
    expect(
      wrapper.get('[data-testid="linked-device-qr"]').attributes('src')
    ).toBe('qr-code-new');

    wrapper.unmount();
  });

  it('stops polling and offers a refresh after the timeout', async () => {
    api.getConnection.mockResolvedValue({
      data: { state: 'connecting', qr_base64: 'qr-code', phone_number: null },
    });

    const wrapper = mountScan({
      state: 'connecting',
      qr_base64: 'qr-code',
    });

    await vi.advanceTimersByTimeAsync(LINKED_DEVICE_POLL_TIMEOUT);
    await nextTick();

    expect(
      wrapper.find('[data-testid="linked-device-qr-expired"]').exists()
    ).toBe(true);
    const callsAtTimeout = api.getConnection.mock.calls.length;

    await vi.advanceTimersByTimeAsync(LINKED_DEVICE_POLL_INTERVAL * 2);
    expect(api.getConnection).toHaveBeenCalledTimes(callsAtTimeout);

    wrapper.unmount();
  });
});
