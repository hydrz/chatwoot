<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import BaseBubble from './Base.vue';
import AudioChip from 'next/message/chips/Audio.vue';
import { useMessageContext } from '../provider.js';

const { t } = useI18n();
const { attachments, contentAttributes } = useMessageContext();

const attachment = computed(() => {
  return attachments.value[0];
});

const transcription = computed(() => contentAttributes.value?.transcription);
const transcriptionStatus = computed(
  () =>
    contentAttributes.value?.transcriptionStatus ??
    contentAttributes.value?.transcription_status
);
const isFailed = computed(() =>
  ['failed', 'failed_unsupported'].includes(transcriptionStatus.value)
);
const isTranscribing = computed(() =>
  ['pending', 'processing'].includes(transcriptionStatus.value)
);
const showTranscription = computed(
  () => !!transcription.value && !isFailed.value
);
const showTranscribing = computed(
  () => !transcription.value && isTranscribing.value && !isFailed.value
);
</script>

<template>
  <BaseBubble class="bg-transparent" data-bubble-name="audio">
    <AudioChip
      :attachment="attachment"
      class="p-2 text-n-slate-12 skip-context-menu"
    />
    <div
      v-if="showTranscription || showTranscribing"
      data-transcription
      class="mt-1.5 px-2.5 pb-1.5"
    >
      <template v-if="showTranscription">
        <span class="block text-xs font-medium text-n-slate-11">
          {{ t('CONVERSATION.VOICE_TRANSCRIPTION.LABEL') }}
        </span>
        <p
          class="mt-0.5 text-sm text-n-slate-11 break-words whitespace-pre-wrap"
        >
          {{ transcription }}
        </p>
      </template>
      <p v-else class="text-sm text-n-slate-11">
        {{ t('CONVERSATION.VOICE_TRANSCRIPTION.IN_PROGRESS') }}
      </p>
    </div>
  </BaseBubble>
</template>
