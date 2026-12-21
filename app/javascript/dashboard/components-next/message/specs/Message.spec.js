import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import Message from '../Message.vue';
import { MESSAGE_STATUS, MESSAGE_TYPES } from '../constants';

const translationState = vi.hoisted(() => ({ content: null }));
const storeGetters = vi.hoisted(() => ({
  getAutoTranslate: {
    enabled: true,
    language: 'French',
    locale: 'en',
  },
  getMessageTranslationState: () => ({
    pending: false,
    failed: false,
    sameLanguage: false,
    sourceLanguage: '',
    originalLanguage: '',
  }),
  getSelectedChat: { inbox_id: 1 },
  getSelectedChatAttachments: [],
  'inboxes/getInbox': () => ({}),
  'inboxes/getInboxById': () => ({}),
  'globalConfig/get': {},
  'globalConfig/isOnChatwootCloud': false,
}));

vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return {
    useMapGetter: key => computed(() => storeGetters[key]),
  };
});

vi.mock('dashboard/composables/useTranslations', async () => {
  const { computed } = await import('vue');
  return {
    useTranslations: () => ({
      hasTranslations: computed(() => !!translationState.content),
      translationContent: computed(() => translationState.content),
    }),
  };
});

vi.mock('vue-router', () => ({
  useRoute: () => ({ query: {} }),
}));

withFullI18n('zh_CN');

const mountMessage = ({
  messageType = MESSAGE_TYPES.INCOMING,
  content = 'Hola',
  senderType = 'Contact',
} = {}) =>
  mount(Message, {
    props: {
      id: 1,
      messageType,
      status: MESSAGE_STATUS.SENT,
      content,
      contentAttributes: {},
      conversationId: 10,
      createdAt: 1,
      currentUserId: 7,
      senderId: 2,
      senderType,
      sender: { id: 2, type: senderType, name: 'Sender' },
      inboxId: 1,
    },
    global: {
      directives: {
        'dompurify-html': (el, binding) => {
          el.innerHTML = binding.value ?? '';
        },
      },
      stubs: {
        Avatar: true,
        CaptainGenerationDetails: true,
        ContextMenu: true,
        ForwardEmailPanel: true,
        ForwardedEmailBanner: true,
        MessageError: true,
        MessageMeta: true,
        MessageStatus: true,
        TranslationToggle: true,
        WhatsappReferral: true,
      },
    },
  });

describe('Message translation band', () => {
  beforeEach(() => {
    translationState.content = null;
  });

  it('shows the original message and the translation together for an incoming message', () => {
    translationState.content = 'Hello translated';

    const wrapper = mountMessage({ content: 'Hola' });

    const bubble = wrapper.find('[data-bubble-name="text"]');
    expect(bubble.text()).toContain('Hola');
    expect(bubble.text()).not.toContain('Hello translated');

    const band = wrapper.find('[data-translation-band]');
    expect(band.exists()).toBe(true);
    expect(band.text()).toContain('译文');
    expect(band.text()).toContain('Hello translated');
    wrapper.unmount();
  });

  it('labels the stored agent text as original on an outgoing reply', () => {
    translationState.content = 'Hello original';

    const wrapper = mountMessage({
      messageType: MESSAGE_TYPES.OUTGOING,
      senderType: 'User',
      content: 'Bonjour envoyé',
    });

    const band = wrapper.find('[data-translation-band]');
    expect(band.exists()).toBe(true);
    expect(band.text()).toContain('原文');
    expect(band.text()).toContain('Hello original');
    expect(wrapper.text()).toContain('Bonjour envoyé');
    wrapper.unmount();
  });

  it('does not render a translation band without a translation', () => {
    const wrapper = mountMessage();

    expect(wrapper.find('[data-translation-band]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('does not render a translation band when the translation matches the message', () => {
    translationState.content = 'Hola';

    const wrapper = mountMessage({ content: 'Hola' });

    expect(wrapper.find('[data-translation-band]').exists()).toBe(false);
    wrapper.unmount();
  });
});
