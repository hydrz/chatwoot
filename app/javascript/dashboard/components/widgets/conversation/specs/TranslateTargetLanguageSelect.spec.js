import { config, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import enConversation from 'dashboard/i18n/locale/en/conversation.json';
import zhCNConversation from 'dashboard/i18n/locale/zh_CN/conversation.json';
import TranslateTargetLanguageSelect from '../TranslateTargetLanguageSelect.vue';

const LANGUAGES = [
  { value: 'en', label: 'English' },
  { value: 'zh', label: 'Chinese' },
  { value: 'ja', label: 'Japanese' },
  { value: 'pt_BR', label: 'Portuguese (Brazil)' },
];

const AUTONYMS = ['English', '中文', '日本語', 'português (Brasil)'];

const originalPlugins = config.global.plugins;

const mountSelect = ({ locale = 'en', props = {} } = {}) => {
  config.global.plugins = [
    createI18n({
      legacy: false,
      locale,
      messages: { en: enConversation, zh_CN: zhCNConversation },
    }),
  ];

  return mount(TranslateTargetLanguageSelect, {
    props: {
      modelValue: 'zh',
      languages: LANGUAGES,
      ...props,
    },
  });
};

afterEach(() => {
  config.global.plugins = originalPlugins;
});

describe('TranslateTargetLanguageSelect', () => {
  it('renders each language with its own autonym under the English interface', () => {
    const wrapper = mountSelect({ locale: 'en' });

    expect(wrapper.findAll('option').map(option => option.text())).toEqual(
      AUTONYMS
    );
    expect(wrapper.find('select').attributes('aria-label')).toBe(
      'Translate replies to'
    );
    wrapper.unmount();
  });

  it('keeps the same autonyms under the Chinese interface', () => {
    const wrapper = mountSelect({ locale: 'zh_CN' });

    expect(wrapper.findAll('option').map(option => option.text())).toEqual(
      AUTONYMS
    );
    expect(wrapper.find('select').attributes('aria-label')).toBe(
      '将回复翻译为'
    );
    wrapper.unmount();
  });

  it('emits the language id when a new language is selected', async () => {
    const wrapper = mountSelect({ locale: 'zh_CN' });

    await wrapper.find('select').setValue('pt_BR');

    expect(wrapper.emitted('update:modelValue')).toEqual([['pt_BR']]);
    wrapper.unmount();
  });

  it('falls back to the provided label when the language name is unknown', () => {
    const wrapper = mountSelect({
      locale: 'zh_CN',
      props: {
        modelValue: 'zzz',
        languages: [{ value: 'zzz', label: 'Fallback label' }],
      },
    });

    expect(wrapper.find('option').text()).toBe('Fallback label');
    wrapper.unmount();
  });

  it('shows the localized placeholder when no language is selected', () => {
    const wrapper = mountSelect({
      locale: 'zh_CN',
      props: { modelValue: '' },
    });

    expect(wrapper.find('option').text()).toBe('选择语言');
    wrapper.unmount();
  });
});
