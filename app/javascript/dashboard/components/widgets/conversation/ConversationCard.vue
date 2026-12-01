<script setup>
import { computed, ref, watch } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import ConversationAPI from 'dashboard/api/conversations';
import { getLastMessage } from 'dashboard/helper/conversationHelper';
import Avatar from 'next/avatar/Avatar.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import MessagePreview from './MessagePreview.vue';
import InboxName from '../InboxName.vue';
import TimeAgo from 'dashboard/components/ui/TimeAgo.vue';
import CardPriorityIcon from 'dashboard/components-next/Conversation/ConversationCard/CardPriorityIcon.vue';
import UnreadBadge from 'dashboard/components-next/Conversation/ConversationCard/UnreadBadge.vue';
import SLACardLabel from './components/SLACardLabel.vue';
import VoiceCallStatus from './VoiceCallStatus.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';

const props = defineProps({
  chat: { type: Object, required: true },
  currentContact: { type: Object, required: true },
  assignee: { type: Object, default: () => ({}) },
  inbox: { type: Object, default: () => ({}) },
  selected: { type: Boolean, default: false },
  isActiveChat: { type: Boolean, default: false },
  // eslint-disable-next-line vue/no-unused-properties -- Preserve the existing public prop for parent components.
  showAssignee: { type: Boolean, default: false },
  showInboxName: { type: Boolean, default: false },
  hideThumbnail: { type: Boolean, default: false },
  compact: { type: Boolean, default: false },
});

const emit = defineEmits([
  'click',
  'contextmenu',
  'selectConversation',
  'deSelectConversation',
]);

const quickLabels = ref([...(props.chat.labels || [])]);
const quickSaving = ref(false);
const quickError = ref('');
const quickAccountLabels = useMapGetter('labels/getLabels');
watch(
  () => props.chat.labels,
  next => {
    quickLabels.value = [...(next || [])];
  },
  { deep: true }
);
const quickCatalogNotice = computed(() =>
  quickLabels.value.includes('click_catalogo')
);
const saveQuickLabel = async e => {
  const value = String(e.target.value || '');
  e.target.value = '';
  if (!value || quickSaving.value) return;
  const pivot = value.indexOf(':');
  const action = value.slice(0, pivot);
  const label = value.slice(pivot + 1);
  if (!label || !['add', 'remove'].includes(action)) return;
  const next =
    action === 'add'
      ? [...new Set([...quickLabels.value, label])]
      : quickLabels.value.filter(x => x !== label);
  if (next.length === quickLabels.value.length) return;
  quickSaving.value = true;
  quickError.value = '';
  try {
    const response = await ConversationAPI.updateLabels(props.chat.id, next);
    quickLabels.value = Array.isArray(response.data?.payload)
      ? response.data.payload
      : next;
  } catch {
    quickError.value = 'No se pudo guardar la etiqueta';
  } finally {
    quickSaving.value = false;
  }
};

const hovered = ref(false);

const accountLabels = useMapGetter('labels/getLabels');
const coloredLabels = computed(() => {
  const set = new Set(quickLabels.value);
  return (accountLabels.value || [])
    .filter(label => set.has(label.title))
    .slice(0, 4);
});
const safeLabelColor = value =>
  /^#[a-f\d]{6}$/i.test(value || '') ? value : '#E5E7EB';
const coloredLabelStyle = value => {
  const color = safeLabelColor(value);
  const parts = [1, 3, 5].map(i => parseInt(color.slice(i, i + 2), 16));
  const isLight =
    (parts[0] * 299 + parts[1] * 587 + parts[2] * 114) / 1000 > 155;
  return { backgroundColor: color, color: isLight ? '#111827' : '#FFFFFF' };
};
const creationDate = computed(() => {
  const value = props.chat.created_at;
  if (!value) return '—';
  const d = new Date(
    (typeof value === 'number' ? value : Number(value)) * 1000
  );
  return Number.isNaN(d.getTime()) ? '—' : d.toLocaleDateString('es-AR');
});
const lastMessageInChat = computed(() => getLastMessage(props.chat));
const outgoingLastMessage = computed(() => {
  const msg = lastMessageInChat.value;
  return (
    msg &&
    (msg.message_type === 1 || msg.message_type === 'outgoing') &&
    !msg.private
  );
});
const deliveryStatus = computed(() => {
  if (!outgoingLastMessage.value) return '';
  const status = lastMessageInChat.value?.status;
  const st =
    typeof status === 'string'
      ? status.toLowerCase()
      : ['sent', 'delivered', 'read', 'failed'][status] || '';
  return st;
});
const deliveryText = computed(
  () =>
    ({
      sent: 'Enviado',
      delivered: 'Entregado',
      read: 'Leído',
      failed: 'Fallido',
    })[deliveryStatus.value] || ''
);
const unreadCount = computed(() => props.chat.unread_count);
const hasUnread = computed(() => unreadCount.value > 0);

const voiceCallData = computed(() => {
  const last = lastMessageInChat.value;
  if (last?.content_type !== 'voice_call' || !last.call) {
    return { status: null, direction: null };
  }
  return {
    status: last.call.status,
    direction: last.call.direction === 'outgoing' ? 'outbound' : 'inbound',
  };
});

// Número real del contacto asociado a la conversación (no el de la bandeja).
const contactPhone = computed(() => {
  const contact = props.chat?.meta?.sender || {};
  const phone =
    props.currentContact?.phone_number || contact.phone_number || '';
  const value = String(phone).trim();
  return /^\+?[0-9\s().-]{7,25}$/.test(value) ? value : '';
});
const showMetaSection = computed(() => {
  return props.showInboxName || props.assignee.name || props.chat.priority;
});

const isAIAssignee = computed(() =>
  ['AgentBot', 'Captain::Assistant'].includes(props.chat?.meta?.assignee_type)
);

const hasSlaPolicyId = computed(
  () => props.chat?.applied_sla?.id && !props.currentContact?.blocked
);

const showLabelsSection = computed(() => {
  return quickLabels.value.length > 0 || hasSlaPolicyId.value;
});

const messagePreviewClass = computed(() => {
  return [
    hasUnread.value ? 'font-medium text-n-slate-12' : 'text-n-slate-11',
    !props.compact && hasUnread.value ? 'ltr:pr-4 rtl:pl-4' : '',
    props.compact && hasUnread.value ? 'ltr:pr-6 rtl:pl-6' : '',
  ];
});

const onThumbnailHover = () => {
  hovered.value = !props.hideThumbnail;
};

const onThumbnailLeave = () => {
  hovered.value = false;
};

const onSelectConversation = checked => {
  if (checked) {
    emit('selectConversation', props.chat.id, props.inbox.id);
  } else {
    emit('deSelectConversation', props.chat.id, props.inbox.id);
  }
};

const selectedModel = computed({
  get: () => props.selected,
  set: value => onSelectConversation(value),
});

watch(
  () => props.chat.id,
  () => {
    hovered.value = false;
  }
);
</script>

<template>
  <div
    class="relative flex items-start flex-grow-0 flex-shrink-0 w-auto max-w-full py-0 cursor-pointer conversation border-b border-n-slate-3 hover:border-n-surface-1 hover:bg-n-alpha-1 dark:hover:bg-n-alpha-3 group hover:z-[1] before:content-[none] before:absolute before:-top-px before:inset-x-0 before:h-px before:bg-n-surface-1 before:pointer-events-none hover:before:content-['']"
    :class="{
      'active animate-card-select bg-n-background !border-n-surface-1':
        isActiveChat,
      'selected bg-n-slate-2 !border-n-surface-1': selected,
      'px-0': compact,
      'px-3': !compact,
    }"
    @click="$emit('click', $event)"
    @contextmenu="$emit('contextmenu', $event)"
  >
    <div
      class="relative"
      @mouseenter="onThumbnailHover"
      @mouseleave="onThumbnailLeave"
    >
      <Avatar
        v-if="!hideThumbnail"
        :name="currentContact.name"
        :src="currentContact.thumbnail"
        :size="32"
        :status="currentContact.availability_status"
        :class="!showInboxName ? 'mt-4' : 'mt-8'"
        hide-offline-status
      >
        <template #overlay="{ size }">
          <label
            v-if="hovered || selected"
            class="flex items-center justify-center rounded-full cursor-pointer absolute inset-0 z-10 backdrop-blur-[2px]"
            :style="{ width: `${size}px`, height: `${size}px` }"
            @click.stop
          >
            <Checkbox v-model="selectedModel" />
          </label>
        </template>
      </Avatar>
    </div>
    <div class="px-0 py-3 flex-1 min-w-0 border-line">
      <div
        v-if="showMetaSection"
        class="flex items-center min-w-0 gap-1"
        :class="{
          'ltr:ml-2 rtl:mr-2': !compact,
          'mx-2': compact,
        }"
      >
        <div
          v-if="showInboxName"
          class="flex items-center min-w-0 flex-1 gap-4"
        >
          <InboxName :inbox="inbox" class="flex-shrink-0 min-w-0 max-w-[45%]" />
          <span
            v-if="contactPhone"
            class="text-n-slate-11 text-xs font-semibold whitespace-nowrap truncate min-w-0"
            :title="contactPhone"
            >{{ contactPhone }}</span
          >
        </div>
        <div
          class="flex items-baseline gap-2 flex-shrink-0"
          :class="{
            'flex-1 justify-between': !showInboxName,
          }"
        >
          <span
            v-if="assignee.name"
            class="text-n-slate-11 text-xs font-medium leading-3 py-0.5 px-0 inline-flex items-center gap-px truncate"
          >
            <Icon
              :icon="isAIAssignee ? 'i-lucide-bot' : 'i-lucide-user-round'"
              class="size-3 text-n-slate-11 flex-shrink-0"
            />
            <span class="truncate">{{ assignee.name }}</span>
          </span>
          <CardPriorityIcon
            :priority="chat.priority"
            class="flex-shrink-0 !size-3.5"
          />
        </div>
      </div>
      <h4
        class="conversation--user text-sm my-0 mx-2 capitalize pt-0.5 text-ellipsis overflow-hidden whitespace-nowrap flex-1 min-w-0 ltr:pr-16 rtl:pl-16 text-n-slate-12"
        :class="hasUnread ? 'font-semibold' : 'font-medium'"
      >
        {{ currentContact.name }}
      </h4>
      <VoiceCallStatus
        v-if="voiceCallData.status"
        key="voice-status-row"
        :status="voiceCallData.status"
        :direction="voiceCallData.direction"
        :message-preview-class="messagePreviewClass"
      />
      <div
        v-else-if="lastMessageInChat"
        key="message-preview"
        class="flex items-center gap-1 mx-2 min-w-0 h-6"
      >
        <MessagePreview
          :message="lastMessageInChat"
          irlandes-direction
          class="leading-6 h-6 flex-1 min-w-0 text-sm"
          :class="messagePreviewClass"
        />
        <span
          v-if="outgoingLastMessage && deliveryText"
          :title="deliveryText"
          :aria-label="deliveryText"
          class="text-xs font-bold flex-shrink-0"
          :class="
            deliveryStatus === 'read'
              ? 'text-[#2395ff]'
              : deliveryStatus === 'failed'
                ? 'text-red-500'
                : 'text-n-slate-9'
          "
          >{{
            deliveryStatus === 'sent'
              ? '✓'
              : deliveryStatus === 'failed'
                ? '!'
                : '✓✓'
          }}</span
        >
      </div>
      <p
        v-else
        key="no-messages"
        class="text-n-slate-11 text-sm my-0 mx-2 leading-6 h-6 flex-1 min-w-0 overflow-hidden text-ellipsis whitespace-nowrap"
        :class="messagePreviewClass"
      >
        <fluent-icon
          size="16"
          class="-mt-0.5 align-middle inline-block text-n-slate-10"
          icon="info"
        />
        <span class="mx-0.5">
          {{ $t(`CHAT_LIST.NO_MESSAGES`) }}
        </span>
      </p>
      <div
        class="absolute flex flex-col ltr:right-3 rtl:left-3"
        :class="showMetaSection ? 'top-8' : 'top-4'"
      >
        <span
          class="ml-auto font-normal leading-3 text-[10px] text-n-slate-9"
          :title="'Creación: ' + creationDate"
          >{{ $t('IRLANDES_UI.L_d8c1129d1935') }} {{ creationDate }}</span
        >
        <span
          class="ml-auto font-normal leading-4 text-xxs"
          :title="$t('IRLANDES_UI.L_75c1a72b0cf0')"
        >
          <TimeAgo
            :last-activity-timestamp="chat.timestamp"
            :created-at-timestamp="chat.created_at"
            :conversation-id="chat.id"
          />
        </span>
        <div
          class="flex items-center gap-1 ltr:ml-auto rtl:mr-auto"
          @click.stop
        >
          <span
            v-if="quickCatalogNotice"
            :title="
              chat.custom_attributes?.fecha_ultimo_click_catalogo ||
              'Abrió el catálogo'
            "
            >{{ $t('IRLANDES_UI.L_3ee9a9d6f044') }}</span
          >
          <select
            :disabled="quickSaving"
            :aria-label="$t('IRLANDES_UI.L_cb09ac8bd644')"
            :title="$t('IRLANDES_UI.L_923196dfb86d')"
            class="w-10 h-5 text-xs rounded border border-n-slate-5 bg-n-surface-1"
            @click.stop
            @change.stop="saveQuickLabel"
          >
            <option value="">{{ $t('IRLANDES_UI.L_c11ff93bfe7d') }}</option>
            <option
              v-for="label in quickAccountLabels || []"
              :key="'a' + label.id"
              :value="'add:' + label.title"
            >
              + {{ label.title }}
            </option>
            <option
              v-for="label in quickAccountLabels || []"
              :key="'r' + label.id"
              :value="'remove:' + label.title"
            >
              − {{ label.title }}
            </option>
          </select>
          <!-- prettier-ignore -->
          <span
            v-if="quickError"
            class="text-red-500"
            :title="quickError"
          >
            !
          </span>
        </div>
        <UnreadBadge
          v-if="hasUnread"
          :count="unreadCount"
          class="ltr:ml-auto rtl:mr-auto mt-1"
        />
      </div>
      <div
        v-if="showLabelsSection"
        class="flex flex-wrap gap-1 mx-2 mt-1 mb-1 min-w-0"
      >
        <SLACardLabel
          v-if="hasSlaPolicyId"
          :chat="chat"
          class="ltr:mr-1 rtl:ml-1"
        />
        <span
          v-for="label in coloredLabels"
          :key="label.id || label.title"
          class="rounded-md px-1.5 py-0.5 text-[10px] font-semibold max-w-full truncate"
          :title="label.title"
          :style="coloredLabelStyle(label.color)"
          >{{ label.title }}</span
        >
      </div>
    </div>
  </div>
</template>
