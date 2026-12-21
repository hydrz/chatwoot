<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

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

const { t } = useI18n();

const selectedLanguage = computed({
  get: () => props.modelValue,
  set: value => emit('update:modelValue', value),
});

const resolveAutonym = code => {
  if (typeof Intl.DisplayNames !== 'function') return null;

  try {
    return new Intl.DisplayNames([code], { type: 'language' }).of(code);
  } catch {
    return null;
  }
};

const languageOptions = computed(() =>
  props.languages.map(language => {
    const code = language.value.replace(/_/g, '-');
    const autonym = resolveAutonym(code);
    const label =
      autonym && autonym.toLowerCase() !== code.toLowerCase()
        ? autonym
        : language.label;

    return { value: language.value, label };
  })
);
</script>

<template>
  <select
    v-model="selectedLanguage"
    :aria-label="t('CONVERSATION.REPLYBOX.TRANSLATE_TARGET.LABEL')"
    :title="t('CONVERSATION.REPLYBOX.TRANSLATE_TARGET.LABEL')"
    :disabled="disabled"
    class="h-8 max-w-40 px-2 text-sm truncate border rounded-lg border-n-weak bg-n-solid-2 text-n-slate-12 focus:outline-none focus:ring-1 focus:ring-n-brand disabled:cursor-not-allowed disabled:opacity-50"
  >
    <option v-if="!modelValue" value="" disabled>
      {{ t('CONVERSATION.REPLYBOX.TRANSLATE_TARGET.PLACEHOLDER') }}
    </option>
    <option
      v-for="language in languageOptions"
      :key="language.value"
      :value="language.value"
    >
      {{ language.label }}
    </option>
  </select>
</template>
