import { mount } from '@vue/test-utils';
import { defineComponent, h, nextTick, ref } from 'vue';
import { createStore } from 'vuex';
import { useTranslationTargetLanguage } from 'dashboard/composables/useTranslationTargetLanguage';
import {
  getStoredTranslationTarget,
  setStoredTranslationTarget,
  translationTargetStorageKey,
} from 'dashboard/helper/outgoingTranslation';
import { LocalStorage } from 'shared/helpers/localStorage';

const buildStore = ({ autoTranslateLanguage = 'French' } = {}) =>
  createStore({
    state: {},
    getters: {
      getCurrentAccountId: () => 1,
      getAutoTranslate: () => ({ language: autoTranslateLanguage }),
    },
  });

const mountHarness = ({ conversationId, ...storeOptions }) => {
  const store = buildStore(storeOptions);
  const Harness = defineComponent({
    setup() {
      return useTranslationTargetLanguage(conversationId);
    },
    render() {
      return h('div');
    },
  });

  const wrapper = mount(Harness, { global: { plugins: [store] } });
  return { wrapper };
};

afterEach(() => {
  LocalStorage.clearAll();
});

describe('useTranslationTargetLanguage', () => {
  it('initializes from the conversation language on first access', () => {
    const { wrapper } = mountHarness({ conversationId: ref(21) });

    expect(wrapper.vm.targetLanguage).toBe('fr');
    wrapper.unmount();
  });

  it('stores a new choice for the conversation without overwriting the account choice', () => {
    setStoredTranslationTarget(1, 'es');
    setStoredTranslationTarget(1, 'de', 22);
    const { wrapper } = mountHarness({ conversationId: ref(22) });

    expect(wrapper.vm.targetLanguage).toBe('de');

    wrapper.vm.setTargetLanguage('ja');

    expect(wrapper.vm.targetLanguage).toBe('ja');
    expect(getStoredTranslationTarget(1, 22)).toBe('ja');
    expect(LocalStorage.get(translationTargetStorageKey(1))).toBe('es');
    wrapper.unmount();
  });

  it('keeps target language state per conversation when switching', async () => {
    const conversationId = ref(23);
    setStoredTranslationTarget(1, 'de', 23);
    const { wrapper } = mountHarness({ conversationId });

    expect(wrapper.vm.targetLanguage).toBe('de');
    wrapper.vm.setTargetLanguage('ja');

    conversationId.value = 24;
    await nextTick();

    expect(wrapper.vm.targetLanguage).toBe('fr');

    conversationId.value = 23;
    await nextTick();

    expect(wrapper.vm.targetLanguage).toBe('ja');
    wrapper.unmount();
  });
});
