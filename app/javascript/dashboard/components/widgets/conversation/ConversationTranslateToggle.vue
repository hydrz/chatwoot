<script setup>
import { computed } from 'vue';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import Switch from 'next/switch/Switch.vue';

const store = useStore();
const { t } = useI18n();

const currentChat = computed(() => store.getters.getSelectedChat);
const autoTranslate = computed(() => store.getters.getAutoTranslate);
const isEnabled = computed(() => !autoTranslate.value?.disabledInConversation);

const toggleAutoTranslate = async () => {
  const disabled = !autoTranslate.value.disabledInConversation;
  try {
    await store.dispatch('setConversationAutoTranslate', {
      conversationId: currentChat.value.id,
      disabled,
    });
    useAlert(
      disabled
        ? t('CONVERSATION.HEADER.AUTO_TRANSLATE.TURNED_OFF')
        : t('CONVERSATION.HEADER.AUTO_TRANSLATE.TURNED_ON')
    );
  } catch {
    useAlert(t('CONVERSATION.HEADER.AUTO_TRANSLATE.UPDATE_FAILED'));
  }
};
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <div
    v-if="autoTranslate.enabled"
    class="flex items-center gap-1.5 flex-shrink-0"
  >
    <Switch :model-value="isEnabled" @change="toggleAutoTranslate" />
    <span class="text-sm whitespace-nowrap text-n-slate-12">
      {{ t('CONVERSATION.HEADER.AUTO_TRANSLATE.LABEL') }}
    </span>
  </div>
</template>
