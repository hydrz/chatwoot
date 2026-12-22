import { config, mount } from '@vue/test-utils';
import { nextTick } from 'vue';
import { createI18n } from 'vue-i18n';
import enConversation from 'dashboard/i18n/locale/en/conversation.json';
import enComponents from 'dashboard/i18n/locale/en/components.json';
import zhCNConversation from 'dashboard/i18n/locale/zh_CN/conversation.json';
import zhCNComponents from 'dashboard/i18n/locale/zh_CN/components.json';
import TranslateTargetLanguageSelect from '../TranslateTargetLanguageSelect.vue';

const LANGUAGES = [
  { value: 'en', label: 'English' },
  { value: 'zh', label: 'Chinese' },
  { value: 'ja', label: 'Japanese' },
  { value: 'ar', label: 'Arabic' },
  { value: 'pt_BR', label: 'Portuguese (Brazil)' },
];

const originalPlugins = config.global.plugins;

const mountSelect = ({ locale = 'en', props = {} } = {}) => {
  config.global.plugins = [
    createI18n({
      legacy: false,
      locale,
      messages: {
        en: { ...enConversation, ...enComponents },
        zh_CN: { ...zhCNConversation, ...zhCNComponents },
      },
    }),
  ];

  return mount(TranslateTargetLanguageSelect, {
    props: {
      modelValue: 'zh',
      languages: LANGUAGES,
      ...props,
    },
    attachTo: document.body,
  });
};

const openSelect = async wrapper => {
  await wrapper.find('button').trigger('click');
  await nextTick();
};

const mockTriggerRect = (wrapper, rect) => {
  wrapper.find('button').element.getBoundingClientRect = () => ({
    x: rect.left,
    y: 0,
    top: 0,
    bottom: 32,
    width: rect.right - rect.left,
    height: 32,
    toJSON: () => ({}),
    ...rect,
  });
};

const panelElement = wrapper =>
  wrapper.find('[role="listbox"]').element.closest('.z-50');

const search = async (wrapper, value) => {
  await wrapper.find('input[type="search"]').setValue(value);
  await nextTick();
};

const optionRows = wrapper => wrapper.findAll('[data-language-option]');

const optionTitles = wrapper => optionRows(wrapper).map(row => row.text());

const scrollIntoView = vi.fn();

beforeEach(() => {
  Element.prototype.scrollIntoView = scrollIntoView;
});

afterEach(() => {
  config.global.plugins = originalPlugins;
  document.body.innerHTML = '';
  scrollIntoView.mockReset();
});

describe('TranslateTargetLanguageSelect', () => {
  it('shows the selected autonym on the trigger under the English interface', () => {
    const wrapper = mountSelect({ locale: 'en' });

    expect(wrapper.find('button').text()).toBe('中文');
    expect(wrapper.find('button').attributes('aria-label')).toBe(
      'Translate replies to'
    );
    wrapper.unmount();
  });

  it('keeps the selected autonym and localized aria label under the Chinese interface', () => {
    const wrapper = mountSelect({ locale: 'zh_CN' });

    expect(wrapper.find('button').text()).toBe('中文');
    expect(wrapper.find('button').attributes('aria-label')).toBe(
      '将回复翻译为'
    );
    wrapper.unmount();
  });

  it('shows the localized placeholder when no language is selected', () => {
    const wrapper = mountSelect({
      locale: 'zh_CN',
      props: { modelValue: '' },
    });

    expect(wrapper.find('button').text()).toBe('选择语言');
    wrapper.unmount();
  });

  it('renders each option with its autonym and an English subtitle only when they differ', async () => {
    const wrapper = mountSelect({ locale: 'zh_CN' });
    await openSelect(wrapper);

    expect(optionTitles(wrapper)).toEqual([
      'English',
      '中文Chinese',
      '日本語Japanese',
      'العربيةArabic',
      'português (Brasil)Portuguese (Brazil)',
    ]);
    const englishRow = optionRows(wrapper)[0];
    expect(englishRow.find('[data-language-subtitle]').exists()).toBe(false);
    const chineseRow = optionRows(wrapper)[1];
    expect(chineseRow.find('[data-language-subtitle]').text()).toBe('Chinese');
    wrapper.unmount();
  });

  it('highlights the selected language and scrolls it into view when opened', async () => {
    const wrapper = mountSelect({
      locale: 'en',
      props: { modelValue: 'ja' },
    });
    await openSelect(wrapper);

    const rows = optionRows(wrapper);
    expect(rows[2].classes()).toContain('bg-n-alpha-2');
    expect(rows[0].classes()).not.toContain('bg-n-alpha-2');
    expect(scrollIntoView).toHaveBeenCalledWith({ block: 'center' });
    wrapper.unmount();
  });

  it('filters by autonym, English name, UI-language name and language code', async () => {
    const wrapper = mountSelect({ locale: 'zh_CN' });
    await openSelect(wrapper);

    await search(wrapper, '日本語');
    expect(optionRows(wrapper)).toHaveLength(1);
    expect(optionRows(wrapper)[0].text()).toContain('日本語');

    await search(wrapper, 'Chinese');
    expect(optionRows(wrapper)).toHaveLength(1);
    expect(optionRows(wrapper)[0].text()).toContain('中文');

    await search(wrapper, '阿拉伯语');
    expect(optionRows(wrapper)).toHaveLength(1);
    expect(optionRows(wrapper)[0].text()).toContain('العربية');

    await search(wrapper, 'pt_BR');
    expect(optionRows(wrapper)).toHaveLength(1);
    expect(optionRows(wrapper)[0].text()).toContain('português (Brasil)');
    wrapper.unmount();
  });

  it('selects the first filtered option with Enter and closes the panel', async () => {
    const wrapper = mountSelect({ locale: 'en' });
    await openSelect(wrapper);
    await search(wrapper, 'Japanese');

    await wrapper
      .find('input[type="search"]')
      .trigger('keydown', { key: 'Enter' });

    expect(wrapper.emitted('update:modelValue')).toEqual([['ja']]);
    expect(wrapper.find('[role="listbox"]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('moves the highlight with arrow keys and selects it with Enter', async () => {
    const wrapper = mountSelect({ locale: 'en' });
    await openSelect(wrapper);
    const input = wrapper.find('input[type="search"]');

    await input.trigger('keydown', { key: 'ArrowDown' });
    await nextTick();

    expect(optionRows(wrapper)[2].classes()).toContain('bg-n-alpha-2');

    await input.trigger('keydown', { key: 'Enter' });

    expect(wrapper.emitted('update:modelValue')).toEqual([['ja']]);
    wrapper.unmount();
  });

  it('closes the panel with Escape', async () => {
    const wrapper = mountSelect({ locale: 'en' });
    await openSelect(wrapper);

    await wrapper
      .find('input[type="search"]')
      .trigger('keydown', { key: 'Escape' });

    expect(wrapper.find('[role="listbox"]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('closes the panel when clicking outside', async () => {
    const wrapper = mountSelect({ locale: 'en' });
    await openSelect(wrapper);
    expect(wrapper.find('[role="listbox"]').exists()).toBe(true);
    await new Promise(resolve => {
      setTimeout(resolve, 0);
    });

    document.body.dispatchEvent(
      new MouseEvent('click', { bubbles: true, detail: 1 })
    );
    await nextTick();

    expect(wrapper.find('[role="listbox"]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('emits the language id when an option is selected', async () => {
    const wrapper = mountSelect({ locale: 'zh_CN' });
    await openSelect(wrapper);

    await optionRows(wrapper)[4].trigger('click');

    expect(wrapper.emitted('update:modelValue')).toEqual([['pt_BR']]);
    expect(wrapper.find('[role="listbox"]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('aligns the panel to the inline end when the trigger is near the right edge', async () => {
    const wrapper = mountSelect({ locale: 'en' });
    mockTriggerRect(wrapper, { left: 800, right: 920 });
    await openSelect(wrapper);

    const panel = panelElement(wrapper);
    expect(panel.classList.contains('ltr:right-0')).toBe(true);
    expect(panel.classList.contains('ltr:left-0')).toBe(false);
    expect(panel.classList.contains('max-w-[calc(100vw-1rem)]')).toBe(true);
    wrapper.unmount();
  });

  it('aligns the panel to the inline start when opening left would overflow the viewport', async () => {
    const wrapper = mountSelect({ locale: 'en' });
    mockTriggerRect(wrapper, { left: 120, right: 240 });
    await openSelect(wrapper);

    const panel = panelElement(wrapper);
    expect(panel.classList.contains('ltr:left-0')).toBe(true);
    expect(panel.classList.contains('ltr:right-0')).toBe(false);
    wrapper.unmount();
  });

  it('renders the panel with mobile bottom-sheet classes and a dismissible backdrop', async () => {
    const wrapper = mountSelect({ locale: 'en' });
    await openSelect(wrapper);

    const panel = panelElement(wrapper);
    expect(panel.classList.contains('max-sm:fixed')).toBe(true);
    expect(panel.classList.contains('max-sm:inset-x-0')).toBe(true);
    expect(panel.classList.contains('max-sm:bottom-0')).toBe(true);
    expect(panel.classList.contains('max-sm:w-full')).toBe(true);
    expect(panel.classList.contains('max-sm:max-w-none')).toBe(true);

    const listbox = wrapper.find('[role="listbox"]');
    expect(listbox.classes()).toContain('max-sm:max-h-[60vh]');

    const backdrop = wrapper.find('.bg-n-alpha-black1');
    expect(backdrop.exists()).toBe(true);
    expect(backdrop.classes()).toContain('sm:hidden');
    expect(backdrop.classes()).toContain('fixed');

    await backdrop.trigger('click');
    await nextTick();

    expect(wrapper.find('[role="listbox"]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('falls back to the provided label when the language name is unknown', async () => {
    const wrapper = mountSelect({
      locale: 'zh_CN',
      props: {
        modelValue: 'zzz',
        languages: [{ value: 'zzz', label: 'Fallback label' }],
      },
    });

    expect(wrapper.find('button').text()).toBe('Fallback label');

    await openSelect(wrapper);

    expect(optionRows(wrapper)[0].text()).toBe('Fallback label');
    expect(
      optionRows(wrapper)[0].find('[data-language-subtitle]').exists()
    ).toBe(false);
    wrapper.unmount();
  });
});
