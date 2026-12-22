<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { vOnClickOutside } from '@vueuse/components';

const props = defineProps({
  modelValue: {
    type: String,
    default: '',
  },
  languages: {
    type: Array,
    default: () => [],
  },
  disabled: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['update:modelValue']);

const { t, locale } = useI18n();

const isOpen = ref(false);
const searchQuery = ref('');
const highlightedIndex = ref(0);
const searchInput = ref(null);
const triggerRef = ref(null);
const listRef = ref(null);
const alignStart = ref(false);

const toBCP47 = value => (value ? String(value).replace(/_/g, '-') : '');

const resolveLanguageName = (displayLocale, code) => {
  if (!code || typeof Intl.DisplayNames !== 'function') return null;

  try {
    const name = new Intl.DisplayNames([displayLocale || 'en'], {
      type: 'language',
    }).of(code);
    return name && name.toLowerCase() !== code.toLowerCase() ? name : null;
  } catch {
    return null;
  }
};

const uiLocale = computed(() => toBCP47(locale.value || 'en'));

const languageOptions = computed(() =>
  props.languages.map(language => {
    const code = toBCP47(language.value);
    const englishName = language.label || code;
    const autonym = resolveLanguageName(code, code);
    const primaryLabel = autonym || englishName;
    const secondaryLabel =
      primaryLabel.toLowerCase() !== englishName.toLowerCase()
        ? englishName
        : '';
    const localizedName = resolveLanguageName(uiLocale.value, code);

    return {
      value: language.value,
      primaryLabel,
      secondaryLabel,
      searchText: [
        primaryLabel,
        englishName,
        localizedName,
        language.value,
        code,
      ]
        .filter(Boolean)
        .join(' ')
        .toLowerCase(),
    };
  })
);

const filteredOptions = computed(() => {
  const query = searchQuery.value.trim().toLowerCase();
  if (!query) return languageOptions.value;
  return languageOptions.value.filter(option =>
    option.searchText.includes(query)
  );
});

const selectedOption = computed(() =>
  languageOptions.value.find(option => option.value === props.modelValue)
);

const triggerLabel = computed(
  () =>
    selectedOption.value?.primaryLabel ||
    t('CONVERSATION.REPLYBOX.TRANSLATE_TARGET.PLACEHOLDER')
);

const ariaLabel = computed(() =>
  t('CONVERSATION.REPLYBOX.TRANSLATE_TARGET.LABEL')
);

const closeDropdown = ({ restoreFocus = false } = {}) => {
  isOpen.value = false;
  searchQuery.value = '';
  highlightedIndex.value = 0;
  if (restoreFocus) {
    nextTick(() => triggerRef.value?.focus());
  }
};

const handleClickOutside = () => closeDropdown();

const PANEL_WIDTH = 288;
const VIEWPORT_EDGE_GAP = 8;
const VIEWPORT_HORIZONTAL_PADDING = 16;

const updatePanelAlignment = () => {
  const trigger = triggerRef.value;
  if (!trigger) return;

  const rect = trigger.getBoundingClientRect();
  const viewportWidth = window.innerWidth;
  const panelWidth = Math.min(
    PANEL_WIDTH,
    viewportWidth - VIEWPORT_HORIZONTAL_PADDING
  );
  const isRtl =
    document.documentElement.dir === 'rtl' ||
    getComputedStyle(trigger).direction === 'rtl';

  if (isRtl) {
    alignStart.value =
      rect.left + panelWidth <= viewportWidth - VIEWPORT_EDGE_GAP;
  } else {
    alignStart.value = rect.right - panelWidth < VIEWPORT_EDGE_GAP;
  }
};

const openDropdown = () => {
  if (props.disabled) return;
  updatePanelAlignment();
  isOpen.value = true;
  searchQuery.value = '';
  const selectedIndex = languageOptions.value.findIndex(
    option => option.value === props.modelValue
  );
  highlightedIndex.value = selectedIndex >= 0 ? selectedIndex : 0;
  nextTick(() => {
    searchInput.value?.focus();
    const optionElement =
      listRef.value?.querySelectorAll('[data-language-option]')[
        highlightedIndex.value
      ];
    optionElement?.scrollIntoView?.({ block: 'center' });
  });
};

const toggleDropdown = () => {
  if (isOpen.value) {
    closeDropdown();
  } else {
    openDropdown();
  }
};

const selectOption = option => {
  emit('update:modelValue', option.value);
  closeDropdown({ restoreFocus: true });
};

const onSearchInput = event => {
  searchQuery.value = event.target.value;
  highlightedIndex.value = 0;
};

const onKeydown = event => {
  if (!isOpen.value) return;

  const options = filteredOptions.value;
  if (event.key === 'ArrowDown') {
    event.preventDefault();
    if (!options.length) return;
    highlightedIndex.value = (highlightedIndex.value + 1) % options.length;
  } else if (event.key === 'ArrowUp') {
    event.preventDefault();
    if (!options.length) return;
    highlightedIndex.value =
      (highlightedIndex.value - 1 + options.length) % options.length;
  } else if (event.key === 'Enter') {
    event.preventDefault();
    const option = options[highlightedIndex.value] || options[0];
    if (option) selectOption(option);
  } else if (event.key === 'Escape') {
    event.preventDefault();
    closeDropdown({ restoreFocus: true });
  }
};

watch(filteredOptions, options => {
  if (highlightedIndex.value >= options.length) {
    highlightedIndex.value = 0;
  }
});
</script>

<template>
  <div
    v-on-click-outside="handleClickOutside"
    class="relative inline-block max-w-40"
  >
    <button
      ref="triggerRef"
      type="button"
      :aria-label="ariaLabel"
      :title="ariaLabel"
      :disabled="disabled"
      :aria-expanded="isOpen"
      aria-haspopup="listbox"
      class="flex items-center justify-between gap-1 h-8 max-w-40 px-2 text-sm truncate border rounded-lg border-n-weak bg-n-solid-2 text-n-slate-12 focus:outline-none focus:ring-1 focus:ring-n-brand disabled:cursor-not-allowed disabled:opacity-50"
      @click="toggleDropdown"
    >
      <span class="truncate">{{ triggerLabel }}</span>
      <span
        class="i-lucide-chevron-down size-3.5 shrink-0 text-n-slate-11"
        aria-hidden="true"
      />
    </button>

    <div
      v-if="isOpen"
      class="sm:hidden fixed inset-0 z-40 bg-n-alpha-black1"
      aria-hidden="true"
      @click="closeDropdown()"
    />

    <div
      v-if="isOpen"
      class="absolute z-50 mt-1 w-72 max-w-[calc(100vw-1rem)] overflow-hidden rounded-lg border shadow-lg border-n-strong bg-n-solid-1 max-sm:fixed max-sm:inset-x-0 max-sm:bottom-0 max-sm:top-auto max-sm:w-full max-sm:max-w-none max-sm:m-0 max-sm:mt-0 max-sm:rounded-t-2xl max-sm:rounded-b-none max-sm:border-x-0 max-sm:border-b-0"
      :class="alignStart ? 'ltr:left-0 rtl:right-0' : 'ltr:right-0 rtl:left-0'"
      @keydown="onKeydown"
    >
      <div class="relative border-b border-n-weak">
        <span
          class="absolute i-lucide-search size-4 top-2.5 ltr:left-3 rtl:right-3 text-n-slate-11"
          aria-hidden="true"
        />
        <input
          ref="searchInput"
          :value="searchQuery"
          type="search"
          :placeholder="t('COMBOBOX.SEARCH_PLACEHOLDER')"
          :aria-label="t('COMBOBOX.SEARCH_PLACEHOLDER')"
          class="reset-base w-full py-2 text-sm border-none focus:outline-none rounded-t-md bg-n-solid-1 text-n-slate-12 ltr:pl-9 ltr:pr-2 rtl:pr-9 rtl:pl-2"
          @input="onSearchInput"
        />
      </div>
      <ul
        ref="listRef"
        class="py-1 mb-0 overflow-y-auto max-h-60 max-sm:max-h-[60vh]"
        role="listbox"
        :aria-label="ariaLabel"
      >
        <li
          v-for="(option, index) in filteredOptions"
          :key="option.value"
          role="option"
          :aria-selected="option.value === modelValue"
          data-language-option
          class="flex items-center justify-between w-full gap-2 px-3 py-2 text-sm cursor-pointer"
          :class="{
            'bg-n-alpha-2': index === highlightedIndex,
            'font-medium': option.value === modelValue,
          }"
          @mouseenter="highlightedIndex = index"
          @click.stop="selectOption(option)"
        >
          <span class="flex flex-col min-w-0">
            <span class="truncate text-sm text-n-slate-12">
              {{ option.primaryLabel }}
            </span>
            <span
              v-if="option.secondaryLabel"
              data-language-subtitle
              class="truncate text-xs text-n-slate-11"
            >
              {{ option.secondaryLabel }}
            </span>
          </span>
          <span
            v-if="option.value === modelValue"
            class="i-lucide-check size-4 shrink-0 text-n-slate-11"
            aria-hidden="true"
          />
        </li>
        <li
          v-if="!filteredOptions.length"
          class="px-3 py-2 text-sm text-n-slate-11"
        >
          {{ t('COMBOBOX.EMPTY_STATE') }}
        </li>
      </ul>
    </div>
  </div>
</template>
