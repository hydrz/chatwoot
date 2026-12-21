<script setup>
import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import Icon from 'next/icon/Icon.vue';
import { MESSAGE_TYPES } from './constants';
import { useMessageContext } from './provider.js';

defineProps({
  icon: { type: Boolean, default: true },
});

defineOptions({ inheritAttrs: false });

const { id, messageType, contactSide } = useMessageContext();
const autoTranslate = useMapGetter('getAutoTranslate');
const translationState = useMapGetter('getMessageTranslationState');

const state = computed(() => translationState.value(id.value));
const visible = computed(() => state.value.pending || state.value.failed);
const isOutgoing = computed(
  () =>
    !contactSide.value &&
    [MESSAGE_TYPES.OUTGOING, MESSAGE_TYPES.TEMPLATE].includes(messageType.value)
);
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <span
    v-if="visible"
    v-bind="$attrs"
    class="text-xs text-n-slate-11 inline-flex items-center gap-1.5 select-none min-w-0"
  >
    <Icon
      v-if="state.failed"
      icon="i-lucide-triangle-alert"
      class="size-3 text-n-amber-11"
    />
    <Icon
      v-else-if="icon && autoTranslate.language"
      icon="i-lucide-sparkles"
      class="size-3 text-n-iris-9"
      :class="{ 'animate-twinkle motion-reduce:animate-none': state.pending }"
    />
    <span
      v-if="state.pending"
      class="bg-clip-text text-transparent bg-gradient-to-r from-n-iris-9 from-30% via-n-iris-12 to-n-iris-9 to-70% dark:from-n-slate-12 dark:from-40% dark:via-n-iris-9 dark:to-n-slate-12 dark:to-60% bg-[length:300%_100%] animate-text-shimmer motion-reduce:animate-none truncate"
    >
      {{
        isOutgoing
          ? $t('CONVERSATION.TRANSLATING_TO', {
              language: autoTranslate.language,
            })
          : $t('CONVERSATION.TRANSLATING')
      }}
    </span>
    <span v-else class="text-n-amber-11 truncate">
      {{
        isOutgoing
          ? $t('CONVERSATION.TRANSLATION_FAILED')
          : $t('CONVERSATION.CONTACT_TRANSLATION_FAILED')
      }}
    </span>
  </span>
</template>
