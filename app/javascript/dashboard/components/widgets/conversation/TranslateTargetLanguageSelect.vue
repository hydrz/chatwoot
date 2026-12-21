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
</script>

<template>
  <select
    v-model="selectedLanguage"
    :aria-label="t('CONVERSATION.REPLYBOX.TRANSLATE_TARGET.LABEL')"
    :title="t('CONVERSATION.REPLYBOX.TRANSLATE_TARGET.LABEL')"
    :disabled="disabled"
    class="h-8 px-2 text-sm border rounded-lg border-n-weak bg-n-solid-2 text-n-slate-12 focus:outline-none focus:ring-1 focus:ring-n-brand disabled:cursor-not-allowed disabled:opacity-50"
  >
    <option v-if="!modelValue" value="" disabled>
      {{ t('CONVERSATION.REPLYBOX.TRANSLATE_TARGET.PLACEHOLDER') }}
    </option>
    <option
      v-for="language in languages"
      :key="language.value"
      :value="language.value"
    >
      {{ language.label }}
    </option>
  </select>
</template>
