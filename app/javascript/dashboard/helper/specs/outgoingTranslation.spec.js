import {
  findLanguageId,
  getInitialTranslationTarget,
  getStoredTranslationTarget,
  setStoredTranslationTarget,
  shouldTranslateOutgoing,
  translationTargetStorageKey,
} from '../outgoingTranslation';
import { LocalStorage } from 'shared/helpers/localStorage';

const autoTranslate = {
  enabled: true,
  disabledInConversation: false,
  language: 'French',
  agentLanguage: 'English',
  locale: 'en',
};

describe('outgoingTranslation', () => {
  beforeEach(() => {
    LocalStorage.clearAll();
  });

  it('resolves the conversation language name to a language code', () => {
    expect(findLanguageId('French')).toBe('fr');
    expect(findLanguageId('pt_BR')).toBe('pt_BR');
    expect(findLanguageId('fr-CA')).toBe('fr');
    expect(findLanguageId('unknown')).toBe('');
  });

  it('prefers the conversation choice, then the conversation language, then the account fallback', () => {
    expect(
      getInitialTranslationTarget({ accountId: 1, conversationId: 5 })
    ).toBe('');

    setStoredTranslationTarget(1, 'de');

    expect(getStoredTranslationTarget(1)).toBe('de');
    expect(getStoredTranslationTarget(2)).toBe('');
    expect(
      window.localStorage.getItem(translationTargetStorageKey(1))
    ).toBeTruthy();
    expect(
      getInitialTranslationTarget({
        accountId: 1,
        conversationId: 5,
        language: 'French',
      })
    ).toBe('fr');
    expect(
      getInitialTranslationTarget({ accountId: 1, conversationId: 5 })
    ).toBe('de');

    setStoredTranslationTarget(1, 'es', 5);

    expect(getStoredTranslationTarget(1, 5)).toBe('es');
    expect(getStoredTranslationTarget(1, 6)).toBe('');
    expect(
      window.localStorage.getItem(translationTargetStorageKey(1, 5))
    ).toBeTruthy();
    expect(
      getInitialTranslationTarget({
        accountId: 1,
        conversationId: 5,
        language: 'French',
      })
    ).toBe('es');
    expect(
      getInitialTranslationTarget({
        accountId: 1,
        conversationId: 6,
        language: 'French',
      })
    ).toBe('fr');
    expect(
      getInitialTranslationTarget({ accountId: 2, conversationId: 5 })
    ).toBe('');
  });

  it('ignores an unknown stored language', () => {
    LocalStorage.set(translationTargetStorageKey(1, 5), 'not-a-language');

    expect(getStoredTranslationTarget(1, 5)).toBe('');
    expect(
      getInitialTranslationTarget({
        accountId: 1,
        conversationId: 5,
        language: 'French',
      })
    ).toBe('fr');
  });

  it('translates only non-private drafts when the switch is on and the target differs from the agent language', () => {
    const base = {
      autoTranslate,
      targetLanguage: 'fr',
      isPrivate: false,
      content: 'Hello',
    };

    expect(shouldTranslateOutgoing(base)).toBe(true);
    expect(
      shouldTranslateOutgoing({
        ...base,
        autoTranslate: { ...autoTranslate, enabled: false },
      })
    ).toBe(false);
    expect(
      shouldTranslateOutgoing({
        ...base,
        autoTranslate: { ...autoTranslate, disabledInConversation: true },
      })
    ).toBe(false);
    expect(shouldTranslateOutgoing({ ...base, isPrivate: true })).toBe(false);
    expect(shouldTranslateOutgoing({ ...base, targetLanguage: '' })).toBe(
      false
    );
    expect(shouldTranslateOutgoing({ ...base, targetLanguage: 'en' })).toBe(
      false
    );
    expect(shouldTranslateOutgoing({ ...base, content: '   ' })).toBe(false);
  });
});
