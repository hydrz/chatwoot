import languages from 'dashboard/components/widgets/conversation/advancedFilterItems/languages';
import { languageCode } from 'dashboard/store/modules/conversations/helpers';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { LocalStorage } from 'shared/helpers/localStorage';

export const translationTargetLanguages = languages.map(({ id, name }) => ({
  value: id,
  label: name,
}));

export const translationTargetStorageKey = accountId =>
  `${LOCAL_STORAGE_KEYS.TRANSLATION_TARGET_LANGUAGE}_${accountId}`;

export const findLanguageId = language => {
  if (!language) return '';

  const exactMatch = languages.find(
    ({ id, name }) => id === language || name === language
  );
  if (exactMatch) return exactMatch.id;

  const baseCode = languageCode(language);
  return languages.find(({ id }) => id === baseCode)?.id || '';
};

export const getStoredTranslationTarget = accountId => {
  if (!accountId) return '';

  const stored = LocalStorage.get(translationTargetStorageKey(accountId));
  return languages.some(({ id }) => id === stored) ? stored : '';
};

export const setStoredTranslationTarget = (accountId, languageId) => {
  if (!accountId) return;

  const key = translationTargetStorageKey(accountId);
  if (!languageId) {
    LocalStorage.remove(key);
    return;
  }
  LocalStorage.set(key, languageId);
};

export const getInitialTranslationTarget = ({ accountId, language }) =>
  getStoredTranslationTarget(accountId) || findLanguageId(language);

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
