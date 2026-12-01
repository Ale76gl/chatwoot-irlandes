<script setup>
import { ref, watch } from 'vue';
import WhatsAppTemplateParser from 'dashboard/components-next/whatsapp/WhatsAppTemplateParser.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  template: {
    type: Object,
    default: () => ({}),
  },
  conversationId: { type: Number, default: undefined },
  contactId: { type: Number, default: undefined },
  sendRenderedContent: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['sendMessage', 'resetTemplate']);

const resendCatalog = ref(false);
watch(
  () => props.template,
  () => {
    resendCatalog.value = false;
  }
);

const handleSendMessage = payload => {
  if (resendCatalog.value)
    payload.templateParams.irlandes_catalog_resend = true;
  resendCatalog.value = false;
  emit('sendMessage', payload);
};

const handleResetTemplate = () => {
  emit('resetTemplate');
};
</script>

<template>
  <div class="w-full">
    <WhatsAppTemplateParser
      :template="template"
      :send-rendered-content="sendRenderedContent"
      :conversation-id="conversationId"
      :contact-id="contactId"
      @send-message="handleSendMessage"
      @reset-template="handleResetTemplate"
    >
      <template #actions="{ sendMessage, resetTemplate, disabled }">
        <label
          v-if="template.name === 'catalogo_mayorista_link_boton'"
          class="flex items-center gap-2 pb-3 text-sm"
        >
          <input v-model="resendCatalog" type="checkbox" />
          {{ $t('WHATSAPP_TEMPLATES.PARSER.CATALOG_RESEND') }}
        </label>
        <footer class="flex gap-2 justify-end">
          <NextButton
            faded
            slate
            type="reset"
            :label="$t('WHATSAPP_TEMPLATES.PARSER.GO_BACK_LABEL')"
            @click="resetTemplate"
          />
          <NextButton
            type="button"
            :label="$t('WHATSAPP_TEMPLATES.PARSER.SEND_MESSAGE_LABEL')"
            :disabled="disabled"
            @click="sendMessage"
          />
        </footer>
      </template>
    </WhatsAppTemplateParser>
  </div>
</template>
