import { defineComponent, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import AudioBubble from '../Audio.vue';
import { provideMessageContext } from '../../provider.js';

withFullI18n('zh_CN');

const mountAudio = contentAttributes => {
  const TestHost = defineComponent({
    components: { AudioBubble },
    setup() {
      provideMessageContext({
        attachments: ref([
          {
            id: 1,
            fileType: 'audio',
            dataUrl: '/audio.ogg',
            extension: 'ogg',
          },
        ]),
        contentAttributes: ref(contentAttributes),
      });
    },
    template: '<AudioBubble />',
  });

  return mount(TestHost, {
    global: {
      stubs: {
        BaseBubble: { template: '<div><slot /></div>' },
        AudioChip: { template: '<div data-audio-chip />' },
      },
    },
  });
};

describe('Audio bubble transcription', () => {
  it('renders the transcription label and text when a transcription exists', () => {
    const wrapper = mountAudio({
      transcription: 'Hola desde el audio',
      transcriptionStatus: 'completed',
    });

    const region = wrapper.find('[data-transcription]');
    expect(region.exists()).toBe(true);
    expect(region.text()).toContain('转录');
    expect(region.text()).toContain('Hola desde el audio');

    const text = region.find('p');
    expect(text.classes()).toEqual(
      expect.arrayContaining(['text-sm', 'text-n-slate-11'])
    );
  });

  it('renders a subtle transcribing line while pending or processing', () => {
    const pending = mountAudio({ transcriptionStatus: 'pending' });
    expect(pending.find('[data-transcription]').text()).toContain('转录中…');

    const processing = mountAudio({ transcription_status: 'processing' });
    expect(processing.find('[data-transcription]').text()).toContain('转录中…');
  });

  it('renders nothing when transcription failed or is unsupported', () => {
    const failed = mountAudio({ transcriptionStatus: 'failed' });
    expect(failed.find('[data-transcription]').exists()).toBe(false);

    const unsupported = mountAudio({
      transcriptionStatus: 'failed_unsupported',
    });
    expect(unsupported.find('[data-transcription]').exists()).toBe(false);
  });
});
