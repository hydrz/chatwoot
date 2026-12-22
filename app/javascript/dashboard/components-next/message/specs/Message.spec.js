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
  contentAttributes = {},
  attachments = [],
} = {}) =>
  mount(Message, {
    props: {
      id: 1,
      messageType,
      status: MESSAGE_STATUS.SENT,
      content,
      contentAttributes,
      attachments,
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
        AudioChip: { template: '<div data-audio-chip />' },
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
    expect(bubble.text()).toContain('Hello translated');

    const band = bubble.find('[data-translation-band]');
    expect(band.exists()).toBe(true);
    expect(band.classes()).toEqual(
      expect.arrayContaining([
        'mt-2.5',
        'pt-2.5',
        'border-t',
        'border-n-alpha-black1',
      ])
    );
    expect(band.text()).toContain('译文');
    expect(band.text()).toContain('Hello translated');

    const label = band.find('.shrink-0');
    expect(label.classes()).toEqual(
      expect.arrayContaining([
        'text-xs',
        'font-medium',
        'text-n-slate-11',
        'leading-5',
      ])
    );

    const translatedContent = band.find('.prose');
    expect(translatedContent.classes()).toEqual(
      expect.arrayContaining(['min-w-0', 'text-sm'])
    );
    expect(translatedContent.classes()).not.toContain('!text-xs');
    expect(translatedContent.classes()).not.toContain('!text-n-slate-11');

    expect(bubble.html().indexOf('data-translation-band')).toBeLessThan(
      bubble.html().indexOf('message-meta-stub')
    );
    wrapper.unmount();
  });

  it('labels the stored agent text as original on an outgoing reply', () => {
    translationState.content = 'Hello original';

    const wrapper = mountMessage({
      messageType: MESSAGE_TYPES.OUTGOING,
      senderType: 'User',
      content: 'Bonjour envoyé',
    });

    const bubble = wrapper.find('[data-bubble-name="text"]');
    const band = bubble.find('[data-translation-band]');
    expect(band.exists()).toBe(true);
    expect(band.text()).toContain('原文');
    expect(band.text()).toContain('Hello original');
    expect(bubble.text()).toContain('Bonjour envoyé');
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

  it('renders the transcription and its translation band for a voice message', () => {
    translationState.content = 'Hello from the audio';

    const wrapper = mountMessage({
      content: null,
      contentAttributes: {
        transcription: 'Hola desde el audio',
        transcriptionStatus: 'completed',
      },
      attachments: [
        { id: 1, fileType: 'audio', dataUrl: '/audio.ogg', extension: 'ogg' },
      ],
    });

    const bubble = wrapper.find('[data-bubble-name="audio"]');
    expect(bubble.exists()).toBe(true);
    expect(bubble.text()).toContain('Hola desde el audio');

    const band = bubble.find('[data-translation-band]');
    expect(band.exists()).toBe(true);
    expect(band.text()).toContain('译文');
    expect(band.text()).toContain('Hello from the audio');
    wrapper.unmount();
  });

  it('hides the voice translation band when the translation matches the transcription', () => {
    translationState.content = 'Hola desde el audio';

    const wrapper = mountMessage({
      content: null,
      contentAttributes: {
        transcription: 'Hola desde el audio',
        transcriptionStatus: 'completed',
      },
      attachments: [
        { id: 1, fileType: 'audio', dataUrl: '/audio.ogg', extension: 'ogg' },
      ],
    });

    expect(wrapper.find('[data-translation-band]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('prefers message content over transcription when comparing translations', () => {
    translationState.content = 'Hola';

    const wrapper = mountMessage({
      content: 'Hola',
      contentAttributes: {
        transcription: 'Different transcription',
        transcriptionStatus: 'completed',
      },
    });

    expect(wrapper.find('[data-translation-band]').exists()).toBe(false);
    wrapper.unmount();
  });
});
