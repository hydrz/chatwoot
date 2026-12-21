import { defineComponent, ref } from 'vue';
import { mount } from '@vue/test-utils';
import TranslationToggle from '../TranslationToggle.vue';
import { provideMessageContext } from '../provider.js';
import { MESSAGE_TYPES } from '../constants';

const storeGetters = vi.hoisted(() => ({}));

vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return { useMapGetter: key => computed(() => storeGetters[key]) };
});

const mountToggle = ({
  messageType = MESSAGE_TYPES.INCOMING,
  contactSide = messageType === MESSAGE_TYPES.INCOMING,
  language = 'French',
  state = {},
} = {}) => {
  Object.assign(storeGetters, {
    getAutoTranslate: { language, agentLanguage: 'English' },
    getMessageTranslationState: () => ({
      pending: false,
      failed: false,
      sameLanguage: false,
      ...state,
    }),
    getSelectedChatAttachments: [],
  });
  const Host = defineComponent({
    components: { TranslationToggle },
    setup() {
      provideMessageContext({
        id: ref(1),
        contentAttributes: ref({}),
        messageType: ref(messageType),
        contactSide: ref(contactSide),
      });
    },
    template: `<TranslationToggle />`,
  });

  return mount(Host, {
    global: { stubs: { Icon: { template: '<i data-icon />' } } },
  });
};

describe('TranslationToggle', () => {
  it('shows the in-progress label for an incoming message', () => {
    const wrapper = mountToggle({ state: { pending: true } });

    expect(wrapper.text()).toContain('CONVERSATION.TRANSLATING');
    expect(wrapper.find('[data-icon]').exists()).toBe(true);
  });

  it('shows the in-progress label with the contact language for a reply', () => {
    const wrapper = mountToggle({
      state: { pending: true },
      messageType: MESSAGE_TYPES.OUTGOING,
    });

    expect(wrapper.text()).toContain('CONVERSATION.TRANSLATING_TO');
  });

  it('warns when a reply could not be translated', () => {
    const wrapper = mountToggle({
      messageType: MESSAGE_TYPES.OUTGOING,
      state: { failed: true },
    });

    expect(wrapper.text()).toBe('CONVERSATION.TRANSLATION_FAILED');
    expect(wrapper.find('[data-icon]').exists()).toBe(true);
  });

  it('warns when a contact message could not be translated', () => {
    const wrapper = mountToggle({ state: { failed: true } });

    expect(wrapper.text()).toBe('CONVERSATION.CONTACT_TRANSLATION_FAILED');
  });

  it('renders nothing when there is no translation status to report', () => {
    const wrapper = mountToggle({ state: { sameLanguage: true } });

    expect(wrapper.find('span').exists()).toBe(false);
  });
});
