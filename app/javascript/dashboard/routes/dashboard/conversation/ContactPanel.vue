<script setup>
import { computed, watch, onMounted, onUnmounted, ref } from 'vue';
import {
  useMapGetter,
  useFunctionGetter,
  useStore,
} from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

import AccordionItem from 'dashboard/components/Accordion/AccordionItem.vue';
import ContactConversations from './ContactConversations.vue';
import ConversationAction from './ConversationAction.vue';
import ConversationParticipant from './ConversationParticipant.vue';
import ContactInfo from './contact/ContactInfo.vue';
import ContactNotes from './contact/ContactNotes.vue';
import ConversationInfo from './ConversationInfo.vue';
import CustomAttributes from './customAttributes/CustomAttributes.vue';
import SharedFiles from './SharedFiles.vue';
import Draggable from 'vuedraggable';
import MacrosList from './Macros/List.vue';
import ShopifyOrdersList from 'dashboard/components/widgets/conversation/ShopifyOrdersList.vue';
import SidebarActionsHeader from 'dashboard/components-next/SidebarActionsHeader.vue';
import LinearIssuesList from 'dashboard/components/widgets/conversation/linear/IssuesList.vue';
import LinearSetupCTA from 'dashboard/components/widgets/conversation/linear/LinearSetupCTA.vue';
import StripeCustomer from 'dashboard/components/widgets/conversation/StripeCustomer.vue';

const props = defineProps({
  conversationId: {
    type: [Number, String],
    required: true,
  },
  inboxId: {
    type: Number,
    default: undefined,
  },
});

const {
  updateUISettings,
  isContactSidebarItemOpen,
  conversationSidebarItemsOrder,
  toggleSidebarUIState,
  isOnExpandedLayout,
} = useUISettings();

const dragging = ref(false);
const conversationSidebarItems = ref([]);

const shopifyIntegration = useFunctionGetter(
  'integrations/getIntegration',
  'shopify'
);

const isShopifyFeatureEnabled = computed(
  () => shopifyIntegration.value.enabled
);

const { isCloudFeatureEnabled } = useAccount();

const isLinearFeatureEnabled = computed(() =>
  isCloudFeatureEnabled(FEATURE_FLAGS.LINEAR)
);

const linearIntegration = useFunctionGetter(
  'integrations/getIntegration',
  'linear'
);

const isLinearClientIdConfigured = computed(() => {
  return !!linearIntegration.value?.id;
});

const isLinearConnected = computed(
  () => linearIntegration.value?.enabled || false
);

const store = useStore();
const stripeIntegration = useFunctionGetter(
  'integrations/getIntegration',
  'stripe'
);
const currentChat = useMapGetter('getSelectedChat');
const conversationId = computed(() => props.conversationId);
const conversationMetadataGetter = useMapGetter(
  'conversationMetadata/getConversationMetadata'
);
const currentConversationMetaData = computed(() =>
  conversationMetadataGetter.value(conversationId.value)
);
const conversationAdditionalAttributes = computed(
  () => currentConversationMetaData.value.additional_attributes || {}
);

const channelType = computed(() => currentChat.value.meta?.channel);
// Staging-only API mirror inboxes: not real Meta WhatsApp channels.
const isWhatsAppSimulation = computed(
  () =>
    channelType.value === 'Channel::Api' &&
    [5, 6].includes(Number(currentChat.value.inbox_id))
);
const isWhatsApp = computed(
  () => channelType.value === 'Channel::Whatsapp' || isWhatsAppSimulation.value
);
const clockNow = ref(Date.now());
let windowClock;
onMounted(() => {
  windowClock = window.setInterval(() => {
    clockNow.value = Date.now();
  }, 30000);
});
onUnmounted(() => window.clearInterval(windowClock));
const whatsappWindow = computed(() => {
  if (!isWhatsApp.value) return null;
  const chat = currentChat.value;
  const lastLoadedIncoming = (chat.messages || []).reduce((latest, message) => {
    if (message.message_type !== 0 || message.private) return latest;
    return Math.max(latest, Number(message.created_at) || 0);
  }, 0);
  const summary = chat.last_non_activity_message;
  const summaryIncoming =
    summary?.message_type === 0 && !summary.private
      ? Number(summary.created_at) || 0
      : 0;
  const parsed = Math.max(
    Number(chat.last_incoming_message_at) || 0,
    lastLoadedIncoming,
    summaryIncoming
  );
  const label = isWhatsAppSimulation.value ? 'Simulación WhatsApp · ' : '';
  if (!Number.isFinite(parsed) || parsed <= 0) {
    let detail = 'Ventana cerrada · Solo plantilla aprobada';
    if (isWhatsAppSimulation.value) detail = 'Sin mensaje entrante registrado';
    else if (currentChat.value.can_reply)
      detail = 'Ventana: consultando último mensaje';
    return {
      state: currentChat.value.can_reply ? 'unknown' : 'closed',
      text: label + detail,
    };
  }
  const expiry = parsed * 1000 + 24 * 60 * 60 * 1000;
  const remaining = Math.max(0, expiry - clockNow.value);
  if (
    !remaining ||
    (!isWhatsAppSimulation.value && currentChat.value.can_reply === false)
  ) {
    return {
      state: 'closed',
      text:
        label +
        (isWhatsAppSimulation.value
          ? 'Más de 24 h desde el último mensaje'
          : 'Ventana cerrada · Solo plantilla aprobada'),
    };
  }
  const hours = Math.floor(remaining / 3600000);
  const minutes = Math.ceil((remaining % 3600000) / 60000);
  return {
    state: 'open',
    text: `${label}Ventana 24 h · Restan ${hours} h ${minutes} min`,
  };
});

// Display only Meta's reported expiration for the CTWA free-entry-point
// benefit. A referral by itself NEVER implies an expiry timestamp.
const ctwaMetaExpiration = computed(() => {
  if (!isWhatsApp.value) return null;
  const chat = currentChat.value;
  const attrs = chat.custom_attributes || {};
  const referral =
    conversationAdditionalAttributes.value?.referral ||
    chat.additional_attributes?.referral;
  const hasAdSource =
    referral?.source_type === 'ad' ||
    Boolean(attrs.meta_ctwa_clid || attrs.ctwa_clid);
  if (!hasAdSource) return null;

  const raw = attrs.ctwa_meta_expiration_timestamp;
  const metaVerified =
    attrs.ctwa_meta_expiration_source === 'whatsapp_status_webhook';
  if (!metaVerified || !/^\d{10}$/.test(String(raw || ''))) {
    return {
      state: 'unknown',
      text: 'CTWA · Vencimiento no informado por Meta',
      description:
        'El origen del anuncio no confirma por sí solo una ventana de 7 días.',
    };
  }
  const remaining = Math.max(0, Number(raw) * 1000 - clockNow.value);
  if (!remaining) {
    return {
      state: 'closed',
      text: 'CTWA · Período informado por Meta finalizado',
      description:
        'Este vencimiento provino de un webhook de estado de WhatsApp.',
    };
  }
  const days = Math.floor(remaining / 86400000);
  const hours = Math.floor((remaining % 86400000) / 3600000);
  const minutes = Math.ceil((remaining % 3600000) / 60000);
  return {
    state: 'open',
    text: `CTWA · Meta informa: ${days} d ${hours} h ${minutes} min restantes`,
    description:
      'Vencimiento informado por Meta; no modifica la ventana de mensajes libres de 24 h.',
  };
});

const contactGetter = useMapGetter('contacts/getContact');
const contactId = computed(() => currentChat.value.meta?.sender?.id);
const contact = computed(() => contactGetter.value(contactId.value));
const contactAdditionalAttributes = computed(
  () => contact.value.additional_attributes || {}
);

const appliedContactFilter = useMapGetter('getAppliedContactFilter');

const isListScopedToContact = computed(
  () =>
    !isOnExpandedLayout.value &&
    appliedContactFilter.value?.id === contactId.value
);

const getContactDetails = () => {
  if (contactId.value) {
    store.dispatch('contacts/show', { id: contactId.value });
  }
};

watch(contactId, (newContactId, prevContactId) => {
  if (newContactId && newContactId !== prevContactId) {
    getContactDetails();
  }
});

const onDragEnd = () => {
  dragging.value = false;
  updateUISettings({
    conversation_sidebar_items_order: conversationSidebarItems.value,
  });
};

const closeContactPanel = () => {
  updateUISettings({
    is_contact_sidebar_open: false,
    is_copilot_panel_open: false,
  });
};

onMounted(() => {
  conversationSidebarItems.value = conversationSidebarItemsOrder.value;
  getContactDetails();
  store.dispatch('attributes/get', 0);
  store.dispatch('integrations/get');
});
</script>

<template>
  <div class="w-full">
    <SidebarActionsHeader
      :title="$t('CONVERSATION.SIDEBAR.CONTACT')"
      @close="closeContactPanel"
    />
    <div
      v-if="whatsappWindow"
      class="mx-3 my-2 px-3 py-2 rounded-lg border text-xs font-semibold"
      :class="
        whatsappWindow.state === 'open'
          ? 'bg-green-50 text-green-800 border-green-200'
          : whatsappWindow.state === 'closed'
            ? 'bg-amber-50 text-amber-900 border-amber-200'
            : 'bg-n-alpha-2 text-n-slate-11 border-n-weak'
      "
      role="status"
      aria-live="polite"
    >
      <span class="i-lucide-clock size-3.5 inline-block align-middle me-1" />
      {{ whatsappWindow.text }}
      <div class="text-[10px] font-normal mt-1 opacity-75">
        {{
          isWhatsAppSimulation
            ? 'Solo referencia temporal de la copia. No confirma permisos de envío de Meta ni abre la ventana real.'
            : 'Regla de mensajes libres de WhatsApp. No indica una promoción de facturación de 72 h.'
        }}
      </div>
    </div>
    <div
      v-if="ctwaMetaExpiration"
      class="mx-3 my-2 px-3 py-2 rounded-lg border text-xs font-semibold"
      :class="
        ctwaMetaExpiration.state === 'open'
          ? 'bg-blue-50 text-blue-900 border-blue-200'
          : 'bg-n-alpha-2 text-n-slate-11 border-n-weak'
      "
      role="status"
    >
      <span
        class="i-lucide-megaphone size-3.5 inline-block align-middle me-1"
      />
      {{ ctwaMetaExpiration.text }}
      <div class="text-[10px] font-normal mt-1 opacity-75">
        {{ ctwaMetaExpiration.description }}
      </div>
    </div>
    <ContactInfo :contact="contact" :channel-type="channelType" />
    <div class="px-2 pb-8 list-group">
      <Draggable
        :list="conversationSidebarItems"
        animation="200"
        ghost-class="ghost"
        handle=".drag-handle"
        item-key="name"
        class="flex flex-col gap-3"
        @start="dragging = true"
        @end="onDragEnd"
      >
        <template #item="{ element }">
          <div
            v-if="element.name === 'conversation_actions'"
            class="conversation--actions"
          >
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.CONVERSATION_ACTIONS')"
              :is-open="isContactSidebarItemOpen('is_conv_actions_open')"
              @toggle="
                value => toggleSidebarUIState('is_conv_actions_open', value)
              "
            >
              <ConversationAction
                :conversation-id="conversationId"
                :inbox-id="inboxId"
              />
            </AccordionItem>
          </div>
          <div
            v-else-if="element.name === 'conversation_participants'"
            class="conversation--actions"
          >
            <AccordionItem
              :title="$t('CONVERSATION_PARTICIPANTS.SIDEBAR_TITLE')"
              :is-open="isContactSidebarItemOpen('is_conv_participants_open')"
              @toggle="
                value =>
                  toggleSidebarUIState('is_conv_participants_open', value)
              "
            >
              <ConversationParticipant
                :conversation-id="conversationId"
                :inbox-id="inboxId"
              />
            </AccordionItem>
          </div>
          <div v-else-if="element.name === 'conversation_info'">
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.CONVERSATION_INFO')"
              :is-open="isContactSidebarItemOpen('is_conv_details_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_conv_details_open', value)
              "
            >
              <ConversationInfo
                :conversation-attributes="conversationAdditionalAttributes"
                :contact-attributes="contactAdditionalAttributes"
              />
            </AccordionItem>
          </div>
          <div v-else-if="element.name === 'contact_attributes'">
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.CONTACT_ATTRIBUTES')"
              :is-open="isContactSidebarItemOpen('is_contact_attributes_open')"
              compact
              @toggle="
                value =>
                  toggleSidebarUIState('is_contact_attributes_open', value)
              "
            >
              <CustomAttributes
                attribute-type="contact_attribute"
                attribute-from="conversation_contact_panel"
                :contact-id="contact.id"
              />
            </AccordionItem>
          </div>
          <div
            v-else-if="
              element.name === 'previous_conversation' && !isListScopedToContact
            "
          >
            <AccordionItem
              v-if="contact.id"
              :title="
                $t('CONVERSATION_SIDEBAR.ACCORDION.PREVIOUS_CONVERSATION')
              "
              :is-open="isContactSidebarItemOpen('is_previous_conv_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_previous_conv_open', value)
              "
            >
              <ContactConversations
                :contact-id="contact.id"
                :conversation-id="conversationId"
              />
            </AccordionItem>
          </div>
          <woot-feature-toggle
            v-else-if="element.name === 'macros'"
            feature-key="macros"
          >
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.MACROS')"
              :is-open="isContactSidebarItemOpen('is_macro_open')"
              compact
              @toggle="value => toggleSidebarUIState('is_macro_open', value)"
            >
              <MacrosList :conversation-id="conversationId" />
            </AccordionItem>
          </woot-feature-toggle>
          <div
            v-else-if="
              element.name === 'linear_issues' &&
              isLinearFeatureEnabled &&
              isLinearClientIdConfigured
            "
          >
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.LINEAR_ISSUES')"
              :is-open="isContactSidebarItemOpen('is_linear_issues_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_linear_issues_open', value)
              "
            >
              <LinearSetupCTA v-if="!isLinearConnected" />
              <LinearIssuesList v-else :conversation-id="conversationId" />
            </AccordionItem>
          </div>
          <div
            v-else-if="
              element.name === 'shopify_orders' && isShopifyFeatureEnabled
            "
          >
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.SHOPIFY_ORDERS')"
              :is-open="isContactSidebarItemOpen('is_shopify_orders_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_shopify_orders_open', value)
              "
            >
              <ShopifyOrdersList :contact-id="contactId" />
            </AccordionItem>
          </div>
          <div
            v-else-if="
              element.name === 'stripe_customer' &&
              isCloudFeatureEnabled(FEATURE_FLAGS.STRIPE) &&
              stripeIntegration.enabled
            "
          >
            <AccordionItem
              :title="$t('STRIPE_INTEGRATION.TITLE')"
              :is-open="isContactSidebarItemOpen('is_stripe_customer_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_stripe_customer_open', value)
              "
            >
              <StripeCustomer
                v-if="isContactSidebarItemOpen('is_stripe_customer_open')"
                :conversation-id="conversationId"
                :contact-email="contact.email"
              />
            </AccordionItem>
          </div>
          <div v-else-if="element.name === 'contact_notes'">
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.CONTACT_NOTES')"
              :is-open="isContactSidebarItemOpen('is_contact_notes_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_contact_notes_open', value)
              "
            >
              <ContactNotes :contact-id="contactId" />
            </AccordionItem>
          </div>
          <div v-else-if="element.name === 'shared_files'">
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.SHARED_FILES')"
              :is-open="isContactSidebarItemOpen('is_shared_files_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_shared_files_open', value)
              "
            >
              <SharedFiles />
            </AccordionItem>
          </div>
        </template>
      </Draggable>
    </div>
  </div>
</template>

<style lang="scss" scoped>
:deep(.contact--profile) {
  @apply pb-3 border-b border-solid border-n-weak;
}
</style>
