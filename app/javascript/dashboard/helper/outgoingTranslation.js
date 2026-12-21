import languages from 'dashboard/components/widgets/conversation/advancedFilterItems/languages';
import { languageCode } from 'dashboard/store/modules/conversations/helpers';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { LocalStorage } from 'shared/helpers/localStorage';

export const translationTargetLanguages = languages.map(({ id, name }) => ({
  value: id,
  label: name,
}));

const accountTranslationTargetStorageKey = accountId =>
  `${LOCAL_STORAGE_KEYS.TRANSLATION_TARGET_LANGUAGE}_${accountId}`;

export const translationTargetStorageKey = (accountId, conversationId) => {
  const accountKey = accountTranslationTargetStorageKey(accountId);
  return conversationId ? `${accountKey}_${conversationId}` : accountKey;
};

export const findLanguageId = language => {
  if (!language) return '';

  const exactMatch = languages.find(
    ({ id, name }) => id === language || name === language
  );
  if (exactMatch) return exactMatch.id;

  const baseCode = languageCode(language);
  return languages.find(({ id }) => id === baseCode)?.id || '';
};

export const getStoredTranslationTarget = (accountId, conversationId) => {
  if (!accountId) return '';

  const stored = LocalStorage.get(
    translationTargetStorageKey(accountId, conversationId)
  );
  return languages.some(({ id }) => id === stored) ? stored : '';
};

export const setStoredTranslationTarget = (
  accountId,
  languageId,
  conversationId
) => {
  if (!accountId) return;

  const key = translationTargetStorageKey(accountId, conversationId);
  if (!languageId) {
    LocalStorage.remove(key);
    return;
  }
  LocalStorage.set(key, languageId);
};

export const getInitialTranslationTarget = ({
  accountId,
  language,
  conversationId,
}) =>
  (conversationId
    ? getStoredTranslationTarget(accountId, conversationId)
    : '') ||
  findLanguageId(language) ||
  getStoredTranslationTarget(accountId);

export const shouldTranslateOutgoing = ({
  autoTranslate,
  targetLanguage,
  isPrivate,
  content,
}) => {
  if (!autoTranslate?.enabled || autoTranslate.disabledInConversation) {
    return false;
  }
  if (isPrivate) return false;
  if (!targetLanguage || !content?.trim()) return false;

  return languageCode(targetLanguage) !== languageCode(autoTranslate.locale);
};
