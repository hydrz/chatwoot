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

  it('defaults to the conversation language and persists a per-account choice', () => {
    expect(
      getInitialTranslationTarget({ accountId: 1, language: 'French' })
    ).toBe('fr');

    setStoredTranslationTarget(1, 'de');

    expect(getStoredTranslationTarget(1)).toBe('de');
    expect(getStoredTranslationTarget(2)).toBe('');
    expect(
      window.localStorage.getItem(translationTargetStorageKey(1))
    ).toBeTruthy();
    expect(
      getInitialTranslationTarget({ accountId: 1, language: 'French' })
    ).toBe('de');
    expect(
      getInitialTranslationTarget({ accountId: 2, language: 'French' })
    ).toBe('fr');
  });

  it('ignores an unknown stored language', () => {
    LocalStorage.set(translationTargetStorageKey(1), 'not-a-language');

    expect(getStoredTranslationTarget(1)).toBe('');
    expect(
      getInitialTranslationTarget({ accountId: 1, language: 'French' })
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
