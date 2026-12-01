<script setup>
import Icon from 'dashboard/components-next/icon/Icon.vue';
import MessagePreview from './MessagePreview.vue';
import VoiceCallStatus from './VoiceCallStatus.vue';
import UnreadBadge from './UnreadBadge.vue';
import { computed } from 'vue';

const props = defineProps({
  lastMessage: { type: Object, default: null },
  voiceCallStatus: { type: String, default: '' },
  voiceCallDirection: { type: String, default: '' },
  unreadCount: { type: Number, default: 0 },
  showExpandedPreview: { type: Boolean, default: false },
});

const socialPublication = computed(() => {
  const message = props.lastMessage;
  const provider = message?.content_attributes?.meta_comment_provider;
  if (!['instagram', 'facebook'].includes(provider)) return null;

  // Prefer the real video over the old screenshot. Use a photo only when
  // the original publication is an image (or the video is unavailable).
  const attachments = message.attachments || [];
  const video = attachments.find(item => item.file_type === 'video');
  const photo = attachments.find(item => item.file_type === 'image');
  const media = video || photo;
  const url = media?.data_url || '';
  const poster = photo?.thumb_url || '';
  const permalink = message.content_attributes?.media_permalink || '';
  const allowedDomain =
    provider === 'instagram' ? 'instagram.com' : 'facebook.com';
  let link = '';
  try {
    const parsed = new URL(permalink);
    if (
      parsed.protocol === 'https:' &&
      (parsed.hostname === allowedDomain ||
        parsed.hostname.endsWith('.' + allowedDomain))
    ) {
      link = parsed.href;
    }
  } catch {
    /* missing permalink */
  }
  if (!url && !link) return null;
  return { url, poster, link, isVideo: !!video, provider };
});
</script>

<template>
  <div
    class="flex gap-1.5"
    :class="showExpandedPreview ? 'items-end' : 'items-center'"
  >
    <div
      v-if="socialPublication"
      class="flex flex-shrink-0 items-center gap-1"
      @click.stop
    >
      <video
        v-if="socialPublication.isVideo"
        :src="socialPublication.url"
        :poster="socialPublication.poster || undefined"
        controls
        playsinline
        preload="metadata"
        class="h-[78px] w-[118px] rounded object-contain"
        :aria-label="$t('IRLANDES_UI.L_ec7b2656e98b')"
      />
      <img
        v-else-if="socialPublication.url"
        :src="socialPublication.url"
        :alt="'Publicación original de ' + socialPublication.provider"
        loading="lazy"
        class="size-10 rounded object-cover"
      />
      <a
        v-if="socialPublication.link"
        :href="socialPublication.link"
        target="_blank"
        rel="noopener noreferrer"
        :title="'Abrir publicación original en ' + socialPublication.provider"
        class="flex flex-shrink-0 items-center text-n-blue-10 hover:text-n-blue-11"
      >
        <Icon icon="i-lucide-external-link" class="size-4" />
        <span class="text-xs font-medium">{{
          $t('IRLANDES_UI.L_c42846a46976')
        }}</span>
      </a>
    </div>
    <VoiceCallStatus
      v-if="voiceCallStatus"
      key="voice-status-row"
      :status="voiceCallStatus"
      :direction="voiceCallDirection"
      class="min-w-0 flex-1"
      :class="unreadCount > 0 ? 'text-n-slate-12' : 'text-n-slate-11'"
    />
    <MessagePreview
      v-else-if="lastMessage"
      key="message-preview"
      :message="lastMessage"
      :multi-line="showExpandedPreview"
      class="min-w-0 flex-1"
      :class="unreadCount > 0 ? 'text-n-slate-12' : 'text-n-slate-11'"
    />
    <span
      v-else
      key="no-messages"
      class="inline-grid grid-flow-col auto-cols-max items-center gap-1 text-body-main min-w-0 flex-1"
      :class="unreadCount > 0 ? 'text-n-slate-12' : 'text-n-slate-11'"
    >
      <Icon icon="i-lucide-info" class="size-3.5" />
      {{ $t(`CHAT_LIST.NO_MESSAGES`) }}
    </span>

    <UnreadBadge :count="unreadCount" :align-bottom="showExpandedPreview" />
  </div>
</template>
