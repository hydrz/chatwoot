import { flushPromises, mount } from '@vue/test-utils';
import WhatsappLinkedDeviceConnectionCard from '../WhatsappLinkedDeviceConnectionCard.vue';

const api = vi.hoisted(() => ({
  getConnection: vi.fn(),
  reconnect: vi.fn(),
  disconnect: vi.fn(),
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

const INBOX_ID = 7;

const DialogStub = {
  name: 'Dialog',
  template: '<div data-testid="disconnect-dialog" />',
  methods: {
    open: vi.fn(),
    close: vi.fn(),
  },
};

const mountCard = () =>
  mount(WhatsappLinkedDeviceConnectionCard, {
    props: {
      inbox: { id: INBOX_ID, provider: 'linked_device' },
    },
    global: {
      stubs: { Dialog: DialogStub },
    },
  });

describe('WhatsappLinkedDeviceConnectionCard', () => {
  beforeEach(() => {
    api.getConnection.mockReset();
    api.reconnect.mockReset();
    api.disconnect.mockReset();
  });

  it('fetches the real connection state on mount and renders the connected badge with the number', async () => {
    api.getConnection.mockResolvedValue({
      data: {
        state: 'open',
        phone_number: '+15551234567',
        qr_base64: null,
      },
    });

    const wrapper = mountCard();
    await flushPromises();

    expect(api.getConnection).toHaveBeenCalledTimes(1);
    expect(api.getConnection).toHaveBeenCalledWith(INBOX_ID);
    expect(
      wrapper.get('[data-testid="linked-device-status"]').text()
    ).toContain('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.STATUS.CONNECTED');
    expect(
      wrapper.get('[data-testid="linked-device-phone-number"]').text()
    ).toContain('+15551234567');
  });

  it.each([
    ['connecting', 'CONNECTING'],
    ['disconnected', 'DISCONNECTED'],
  ])('renders the %s badge without a phone number', async (state, key) => {
    api.getConnection.mockResolvedValue({
      data: { state, phone_number: null, qr_base64: null },
    });

    const wrapper = mountCard();
    await flushPromises();

    expect(
      wrapper.get('[data-testid="linked-device-status"]').text()
    ).toContain(`SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.STATUS.${key}`);
    expect(
      wrapper.find('[data-testid="linked-device-phone-number"]').exists()
    ).toBe(false);
  });

  it('only disconnects after the confirmation dialog is confirmed', async () => {
    api.getConnection.mockResolvedValue({
      data: {
        state: 'open',
        phone_number: '+15551234567',
        qr_base64: null,
      },
    });
    api.disconnect.mockResolvedValue({ data: { state: 'disconnected' } });

    const wrapper = mountCard();
    await flushPromises();

    await wrapper
      .get('[data-testid="linked-device-disconnect"]')
      .trigger('click');
    expect(api.disconnect).not.toHaveBeenCalled();

    const dialog = wrapper.findComponent({ name: 'Dialog' });
    dialog.vm.$emit('confirm');
    await flushPromises();

    expect(api.disconnect).toHaveBeenCalledWith(INBOX_ID);
    expect(
      wrapper.get('[data-testid="linked-device-status"]').text()
    ).toContain('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.STATUS.DISCONNECTED');
    expect(
      wrapper.find('[data-testid="linked-device-phone-number"]').exists()
    ).toBe(false);
  });

  it('reconnects, expands the QR section and polls the connection', async () => {
    vi.useFakeTimers();
    api.getConnection
      .mockResolvedValueOnce({
        data: { state: 'disconnected', phone_number: null, qr_base64: null },
      })
      .mockResolvedValueOnce({
        data: {
          state: 'open',
          phone_number: '+15551234567',
          qr_base64: null,
        },
      });
    api.reconnect.mockResolvedValue({
      data: {
        state: 'connecting',
        phone_number: null,
        qr_base64: 'qr-code-new',
      },
    });

    const wrapper = mountCard();
    await vi.advanceTimersByTimeAsync(0);

    await wrapper
      .get('[data-testid="linked-device-reconnect"]')
      .trigger('click');
    await vi.advanceTimersByTimeAsync(0);

    expect(api.reconnect).toHaveBeenCalledWith(INBOX_ID);
    expect(
      wrapper.get('[data-testid="linked-device-card-qr"]').attributes('src')
    ).toBe('qr-code-new');

    await vi.advanceTimersByTimeAsync(3000);
    expect(api.getConnection).toHaveBeenCalledTimes(2);
    expect(
      wrapper.get('[data-testid="linked-device-status"]').text()
    ).toContain('SETTINGS.INBOXES.WHATSAPP_LINKED_DEVICE.STATUS.CONNECTED');

    wrapper.unmount();
    vi.useRealTimers();
  });
});
