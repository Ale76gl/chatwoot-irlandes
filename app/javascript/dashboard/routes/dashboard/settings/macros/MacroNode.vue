<script setup>
import { computed, inject, nextTick, ref } from 'vue';
import { useMacros } from 'dashboard/composables/useMacros';
import { useI18n } from 'vue-i18n';
import ActionInput from 'dashboard/components/widgets/AutomationActionInput.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  singleNode: {
    type: Boolean,
    default: false,
  },
  errorKey: {
    type: String,
    default: '',
  },
  fileName: {
    type: String,
    default: '',
  },
});

defineEmits(['resetAction', 'deleteNode']);

const { t } = useI18n();
const macroActionTypes = inject('macroActionTypes');
const { getMacroDropdownValues } = useMacros();

const actionData = defineModel({
  type: Object,
  required: true,
});

const errorMessage = computed(() => {
  if (!props.errorKey) return '';
  return t(`MACROS.ERRORS.${props.errorKey}`);
});

const showActionInput = computed(() => {
  if (actionData.value.action_name === 'send_message') return false;
  const type = macroActionTypes.value.find(
    action => action.key === actionData.value.action_name
  ).inputType;
  return !!type;
});

// Attachment ID remains at index 0; optional caption is index 1.
const attachmentCaption = computed({
  get: () =>
    actionData.value.action_name === 'send_attachment'
      ? (actionData.value.action_params?.[1] ?? '')
      : '',
  set: value => {
    const current = Array.isArray(actionData.value.action_params)
      ? [...actionData.value.action_params]
      : [];
    actionData.value = {
      ...actionData.value,
      action_params: [current[0], value],
    };
  },
});

// Format captions as literal WhatsApp markup, not HTML. Retain selection and cursor.
const captionInput = ref(null);
const wrapCaption = async (before, after = before) => {
  const input = captionInput.value;
  if (!input) return;
  const original = attachmentCaption.value;
  const start = input.selectionStart ?? original.length;
  const end = input.selectionEnd ?? start;
  const selected = original.slice(start, end);
  const placeholder = selected || 'texto';
  const result =
    original.slice(0, start) +
    before +
    placeholder +
    after +
    original.slice(end);
  if (result.length > 1024) return;
  attachmentCaption.value = result;
  await nextTick();
  input.focus();
  input.setSelectionRange(
    start + before.length,
    start + before.length + placeholder.length
  );
};
const prefixCaptionLines = async prefix => {
  const input = captionInput.value;
  if (!input) return;
  const original = attachmentCaption.value;
  const start = input.selectionStart ?? original.length;
  const end = input.selectionEnd ?? start;
  const lineStart = original.lastIndexOf('\n', Math.max(0, start - 1)) + 1;
  const lineEndIndex = original.indexOf('\n', end);
  const lineEnd = lineEndIndex === -1 ? original.length : lineEndIndex;
  const block = original.slice(lineStart, lineEnd);
  const updated = (block || 'texto')
    .split('\n')
    .map(line => prefix + line)
    .join('\n');
  const result =
    original.slice(0, lineStart) + updated + original.slice(lineEnd);
  if (result.length > 1024) return;
  attachmentCaption.value = result;
  await nextTick();
  input.focus();
  input.setSelectionRange(lineStart, lineStart + updated.length);
};

const dropdownValues = () => {
  return getMacroDropdownValues(actionData.value.action_name);
};
</script>

<template>
  <div class="relative flex items-start w-full min-w-0 basis-full">
    <NextButton
      v-if="!singleNode"
      ghost
      sm
      slate
      icon="i-lucide-menu"
      class="absolute cursor-move ltr:-left-10 rtl:-right-10 ltr:mr-2 rtl:ml-2 macros__node-drag-handle"
    />
    <div
      class="flex-grow p-2 ltr:mr-2 rtl:ml-2 rounded-md shadow-sm outline outline-1 outline-n-weak"
      :class="
        errorKey
          ? 'animate-shake bg-n-ruby-8/20 outline-n-ruby-5 dark:outline-n-ruby-5'
          : 'bg-n-background dark:bg-n-solid-1'
      "
    >
      <ActionInput
        v-model="actionData"
        :action-types="macroActionTypes"
        :dropdown-values="dropdownValues()"
        :show-action-input="showActionInput"
        :show-remove-button="false"
        is-macro
        :error-message="errorMessage"
        :initial-file-name="fileName"
        @reset-action="$emit('resetAction')"
      />
      <div
        v-if="actionData.action_name === 'send_attachment'"
        class="block mt-3 text-sm text-n-slate-11"
      >
        <span class="block mb-1 font-medium">{{
          $t('IRLANDES_UI.L_51f03303c208')
        }}</span>
        <div
          class="flex flex-wrap items-center gap-1 mb-2"
          role="toolbar"
          :aria-label="$t('IRLANDES_UI.L_793cab131ec4')"
        >
          <button
            type="button"
            :title="$t('IRLANDES_UI.L_6e5c73160fe7')"
            :aria-label="$t('IRLANDES_UI.L_bd4d2fd19387')"
            class="caption-format-btn font-bold"
            @click="wrapCaption('*')"
          >
            {{ $t('IRLANDES_UI.L_df7e70e50215') }}
          </button>
          <button
            type="button"
            :title="$t('IRLANDES_UI.L_11fe17bb9ffe')"
            :aria-label="$t('IRLANDES_UI.L_e110e424e492')"
            class="caption-format-btn italic"
            @click="wrapCaption('_')"
          >
            {{ $t('IRLANDES_UI.L_a83dd0ccbffe') }}
          </button>
          <button
            type="button"
            :title="$t('IRLANDES_UI.L_bd832b4c058d')"
            :aria-label="$t('IRLANDES_UI.L_543e2c0c0001')"
            class="caption-format-btn line-through"
            @click="wrapCaption('~')"
          >
            {{ $t('IRLANDES_UI.L_8de0b3c47f11') }}
          </button>
          <button
            type="button"
            :title="$t('IRLANDES_UI.L_184680869c54')"
            :aria-label="$t('IRLANDES_UI.L_184680869c54')"
            class="caption-format-btn font-mono"
            @click="wrapCaption('```')"
          >
            &lt;/&gt;
          </button>
          <span class="w-px h-5 bg-n-weak mx-1" aria-hidden="true" />
          <button
            type="button"
            :title="$t('IRLANDES_UI.L_c2418ab9a89c')"
            class="caption-format-btn"
            @click="prefixCaptionLines('- ')"
          >
            {{ $t('IRLANDES_UI.L_9d1f44cac217') }}
          </button>
          <button
            type="button"
            :title="$t('IRLANDES_UI.L_089e8d86c7f3')"
            class="caption-format-btn"
            @click="prefixCaptionLines('1. ')"
          >
            {{ $t('IRLANDES_UI.L_d96064004810') }}
          </button>
          <button
            type="button"
            :title="$t('IRLANDES_UI.L_0b39477fc769')"
            class="caption-format-btn"
            @click="prefixCaptionLines('> ')"
          >
            {{ $t('IRLANDES_UI.L_d26d8f0d7686') }}
          </button>
        </div>
        <textarea
          ref="captionInput"
          v-model="attachmentCaption"
          maxlength="1024"
          rows="3"
          placeholder="Este texto acompaña la imagen, video o documento en el mismo mensaje."
          class="w-full p-2 text-sm rounded-md bg-n-background border border-n-weak text-n-slate-12 resize-y"
        />
        <span class="block mt-1 text-xs text-n-slate-10">
          {{ $t('IRLANDES_UI.L_6895a6dad0f9') }}
        </span>
      </div>
    </div>
    <NextButton
      v-if="!singleNode"
      v-tooltip="$t('MACROS.EDITOR.DELETE_BTN_TOOLTIP')"
      icon="i-lucide-trash-2"
      sm
      faded
      ruby
      class="flex-shrink-0"
      @click="$emit('deleteNode')"
    />
  </div>
</template>

<style scoped>
.caption-format-btn {
  @apply px-2 py-1 rounded-md border border-n-weak text-xs text-n-slate-12 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-current;
}
</style>
