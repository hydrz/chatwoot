import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import ConversationTranslateToggle from '../ConversationTranslateToggle.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: key => key,
  }),
}));

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

const SwitchStub = {
  props: { modelValue: { type: Boolean, default: false } },
  emits: ['change'],
  template:
    '<button data-switch :data-checked="String(modelValue)" @click="$emit(\'change\')"></button>',
};

const mountToggle = ({ autoTranslate, setAutoTranslate = vi.fn() } = {}) => {
  const store = createStore({
    getters: {
      getSelectedChat: () => ({ id: 1, status: 'open' }),
      getAutoTranslate: () => ({
        enabled: true,
        disabledInConversation: false,
        ...autoTranslate,
      }),
    },
    actions: { setConversationAutoTranslate: setAutoTranslate },
  });

  return mount(ConversationTranslateToggle, {
    global: {
      plugins: [store],
      stubs: { Switch: SwitchStub },
    },
  });
};

describe('ConversationTranslateToggle', () => {
  beforeEach(() => {
    useAlert.mockClear();
  });

  it('renders nothing while auto-translate is off for the account', () => {
    const wrapper = mountToggle({ autoTranslate: { enabled: false } });

    expect(wrapper.find('[data-switch]').exists()).toBe(false);
  });

  it('shows the labelled switch and maps the conversation state', () => {
    const enabled = mountToggle();
    const disabled = mountToggle({
      autoTranslate: { disabledInConversation: true },
    });

    expect(enabled.text()).toContain(
      'CONVERSATION.HEADER.AUTO_TRANSLATE.LABEL'
    );
    expect(enabled.find('[data-switch]').exists()).toBe(true);
    expect(enabled.find('[data-switch]').attributes('data-checked')).toBe(
      'true'
    );
    expect(disabled.find('[data-switch]').attributes('data-checked')).toBe(
      'false'
    );
  });

  it('turns auto-translate off for the conversation', async () => {
    const setAutoTranslate = vi.fn().mockResolvedValue();
    const wrapper = mountToggle({ setAutoTranslate });

    await wrapper.find('[data-switch]').trigger('click');
    await flushPromises();

    expect(setAutoTranslate).toHaveBeenCalledWith(expect.anything(), {
      conversationId: 1,
      disabled: true,
    });
    expect(useAlert).toHaveBeenCalledWith(
      'CONVERSATION.HEADER.AUTO_TRANSLATE.TURNED_OFF'
    );
  });

  it('turns auto-translate back on for the conversation', async () => {
    const setAutoTranslate = vi.fn().mockResolvedValue();
    const wrapper = mountToggle({
      autoTranslate: { disabledInConversation: true },
      setAutoTranslate,
    });

    await wrapper.find('[data-switch]').trigger('click');
    await flushPromises();

    expect(setAutoTranslate).toHaveBeenCalledWith(expect.anything(), {
      conversationId: 1,
      disabled: false,
    });
    expect(useAlert).toHaveBeenCalledWith(
      'CONVERSATION.HEADER.AUTO_TRANSLATE.TURNED_ON'
    );
  });

  it('alerts when the change cannot be saved', async () => {
    const wrapper = mountToggle({
      setAutoTranslate: vi.fn().mockRejectedValue(new Error('Failed')),
    });

    await wrapper.find('[data-switch]').trigger('click');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      'CONVERSATION.HEADER.AUTO_TRANSLATE.UPDATE_FAILED'
    );
  });
});
