import { computed, reactive, unref, watch } from 'vue';
import { useStore } from 'vuex';
import {
  getInitialTranslationTarget,
  setStoredTranslationTarget,
} from 'dashboard/helper/outgoingTranslation';

const targetLanguagesByConversation = reactive({});

export const useTranslationTargetLanguage = conversationId => {
  const store = useStore();
  const activeConversationId = computed(() => unref(conversationId));
  const accountId = computed(() => store.getters.getCurrentAccountId);
  const autoTranslateLanguage = computed(
    () => store.getters.getAutoTranslate?.language
  );

  const initializeTargetLanguage = () => {
    const id = activeConversationId.value;
    if (id === null || id === undefined) return;
    if (targetLanguagesByConversation[id]) return;

    targetLanguagesByConversation[id] = getInitialTranslationTarget({
      accountId: accountId.value,
      conversationId: id,
      language: autoTranslateLanguage.value,
    });
  };

  watch(
    [activeConversationId, accountId, autoTranslateLanguage],
    initializeTargetLanguage,
    { immediate: true }
  );

  const targetLanguage = computed(
    () => targetLanguagesByConversation[activeConversationId.value] || ''
  );

  const setTargetLanguage = language => {
    const id = activeConversationId.value;
    if (id === null || id === undefined) return;

    targetLanguagesByConversation[id] = language;
    setStoredTranslationTarget(accountId.value, language, id);
  };

  return { targetLanguage, setTargetLanguage };
};
