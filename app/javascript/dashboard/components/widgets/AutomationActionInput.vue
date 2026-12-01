<script>
import AutomationActionTeamMessageInput from './AutomationActionTeamMessageInput.vue';
import AutomationActionFileInput from './AutomationFileInput.vue';
import WootMessageEditor from 'dashboard/components/widgets/WootWriter/Editor.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import SingleSelect from 'dashboard/components-next/filter/inputs/SingleSelect.vue';
import MultiSelect from 'dashboard/components-next/filter/inputs/MultiSelect.vue';
import NextInput from 'dashboard/components-next/input/Input.vue';

const CONTACT_EMAIL_TOKEN = '{{contact.email}}';
// Irlandes Kanban stage restrictions. Always intersect with account-defined options.
const PIPELINE_STAGE_GROUPS = {
  'WhatsApp Alejandro': [
    'Sin clasificar',
    'Lead entrante',
    'Bienvenida',
    'Catálogo',
    'Precios y descuentos',
    'Presupuesto',
    'Cierre',
    'Formulario Datos Alta',
    'Cliente',
    'Remarketing META',
    'Pendiente de remarketing',
    'Primer contacto',
    'Segundo contacto',
    'Respondió',
    'Recuperado',
  ],
  'WhatsApp Julián': [
    'Sin clasificar',
    'Lead entrante',
    'Bienvenida',
    'Catálogo',
    'Precios y descuentos',
    'Presupuesto',
    'Cierre',
    'Formulario Datos Alta',
    'Cliente',
    'Remarketing META',
    'Pendiente de remarketing',
    'Primer contacto',
    'Segundo contacto',
    'Respondió',
    'Recuperado',
  ],
  'RR. SS.': [
    'Sin clasificar',
    'Lead entrante',
    'Bienvenida',
    'Catálogo',
    'Precios y descuentos',
    'Presupuesto',
    'Cierre',
    'Cliente',
    'Instagram DM',
    'Instagram Comentarios',
    'Facebook Messenger',
    'Facebook Comentario',
    'Remarketing META',
  ],
};

export default {
  components: {
    AutomationActionTeamMessageInput,
    AutomationActionFileInput,
    WootMessageEditor,
    NextButton,
    SingleSelect,
    MultiSelect,
    NextInput,
  },
  props: {
    modelValue: {
      type: Object,
      default: () => null,
    },
    actionTypes: {
      type: Array,
      default: () => [],
    },
    dropdownValues: { type: Array, default: () => [] },
    pipelineOptions: { type: Array, default: () => [] },
    stageOptions: { type: Array, default: () => [] },
    customFieldOptions: { type: Array, default: () => [] },
    errorMessage: {
      type: String,
      default: '',
    },
    showActionInput: {
      type: Boolean,
      default: true,
    },
    initialFileName: {
      type: String,
      default: '',
    },
    isMacro: {
      type: Boolean,
      default: false,
    },
    dropdownMaxHeight: {
      type: String,
      default: 'max-h-80',
    },
  },
  emits: ['update:modelValue', 'input', 'removeAction', 'resetAction'],
  computed: {
    action_name: {
      get() {
        if (!this.modelValue) return null;
        return this.modelValue.action_name;
      },
      set(value) {
        const payload = this.modelValue || {};
        this.$emit('update:modelValue', { ...payload, action_name: value });
        this.$emit('input', { ...payload, action_name: value });
      },
    },
    action_params: {
      get() {
        if (!this.modelValue) return null;
        return this.modelValue.action_params;
      },
      set(value) {
        const payload = this.modelValue || {};
        this.$emit('update:modelValue', { ...payload, action_params: value });
        this.$emit('input', { ...payload, action_params: value });
      },
    },
    inputType() {
      return this.actionTypes.find(action => action.key === this.action_name)
        .inputType;
    },
    actionNameAsSelectModel: {
      get() {
        if (!this.action_name) return null;
        const found = this.actionTypes.find(a => a.key === this.action_name);
        return found ? { id: found.key, name: found.label } : null;
      },
      set(value) {
        this.action_name = value?.id || value;
      },
    },
    actionTypesAsOptions() {
      return this.actionTypes.map(a => ({
        id: a.key,
        name: a.label,
        icon: a.icon,
      }));
    },
    isVerticalLayout() {
      return [
        'team_message',
        'textarea',
        'email',
        'pipeline_stage',
        'first_message_mode',
        'custom_field',
      ].includes(this.inputType);
    },
    selectedPipeline() {
      return Array.isArray(this.action_params)
        ? this.action_params[0] || ''
        : '';
    },
    selectedStage() {
      return Array.isArray(this.action_params)
        ? this.action_params[1] || ''
        : '';
    },
    selectedCustomField() {
      const [scope, key] = Array.isArray(this.action_params)
        ? this.action_params
        : [];
      return (
        this.customFieldOptions.find(
          option => option.scope === scope && option.key === key
        ) || null
      );
    },
    customFieldId() {
      const [scope, key] = Array.isArray(this.action_params)
        ? this.action_params
        : [];
      return scope && key ? scope + ':' + key : '';
    },
    customFieldValue() {
      return Array.isArray(this.action_params)
        ? String(this.action_params[2] ?? '')
        : '';
    },
    pipelineStageOptions() {
      if (!this.selectedPipeline) return [];
      const allowed = PIPELINE_STAGE_GROUPS[this.selectedPipeline] || [];
      return this.stageOptions.filter(option => allowed.includes(option.id));
    },
    castMessageVmodel: {
      get() {
        if (Array.isArray(this.action_params)) {
          return this.action_params[0];
        }
        return this.action_params;
      },
      set(value) {
        this.action_params = value;
      },
    },
  },
  methods: {
    removeAction() {
      this.$emit('removeAction');
    },
    resetAction() {
      this.$emit('resetAction');
    },
    onActionNameChange(value) {
      this.actionNameAsSelectModel = value;
      this.resetAction();
    },
    changeCustomField(event) {
      const option = this.customFieldOptions.find(
        x => x.scope + ':' + x.key === event.target.value
      );
      this.action_params = option ? [option.scope, option.key, ''] : [];
    },
    changeCustomValue(event) {
      const [scope, key] = Array.isArray(this.action_params)
        ? this.action_params
        : [];
      this.action_params = [scope, key, event.target.value];
    },
    changeFirstMessageMode(event) {
      this.action_params = [event.target.value];
    },
    changePipeline(event) {
      this.action_params = [event.target.value, ''];
    },
    changeStage(event) {
      this.action_params = [this.selectedPipeline, event.target.value];
    },
    insertContactEmailToken() {
      const existingEmails = (this.castMessageVmodel || '')
        .split(',')
        .map(email => email.trim())
        .filter(Boolean);

      const hasContactEmail = existingEmails.some(
        email => email.replace(/\s+/g, '') === CONTACT_EMAIL_TOKEN
      );
      if (hasContactEmail) return;

      this.action_params = [[...existingEmails, CONTACT_EMAIL_TOKEN].join(',')];
    },
  },
};
</script>

<template>
  <li class="list-none py-2 first:pt-0 last:pb-0">
    <div
      class="flex flex-col gap-2"
      :class="{ 'animate-wiggle': errorMessage }"
    >
      <div class="flex items-center gap-2">
        <SingleSelect
          :model-value="actionNameAsSelectModel"
          :options="actionTypesAsOptions"
          :dropdown-max-height="dropdownMaxHeight"
          disable-deselect
          class="flex-shrink-0"
          @update:model-value="onActionNameChange"
        />
        <template v-if="showActionInput && !isVerticalLayout">
          <SingleSelect
            v-if="inputType === 'search_select'"
            v-model="action_params"
            :options="dropdownValues"
            :dropdown-max-height="dropdownMaxHeight"
          />
          <MultiSelect
            v-else-if="inputType === 'multi_select'"
            v-model="action_params"
            :options="dropdownValues"
            :dropdown-max-height="dropdownMaxHeight"
          />
          <NextInput
            v-else-if="inputType === 'url'"
            v-model="action_params"
            type="url"
            size="sm"
            :placeholder="$t('AUTOMATION.ACTION.URL_INPUT_PLACEHOLDER')"
          />
          <AutomationActionFileInput
            v-else-if="inputType === 'attachment'"
            v-model="action_params"
            :initial-file-name="initialFileName"
          />
        </template>
        <NextButton
          v-if="!isMacro"
          sm
          solid
          slate
          icon="i-lucide-trash"
          class="flex-shrink-0"
          @click="removeAction"
        />
      </div>
      <div
        v-if="inputType === 'custom_field' && !isMacro"
        class="grid w-full grid-cols-1 gap-3 sm:grid-cols-2"
      >
        <label class="flex flex-col gap-1 text-sm">
          <span>{{ $t('IRLANDES_UI.L_e55fc85c8250') }}</span>
          <select
            :value="customFieldId"
            :aria-label="$t('IRLANDES_UI.L_e55fc85c8250')"
            class="w-full rounded-lg border border-n-weak bg-n-alpha-1 px-3 py-2"
            @change="changeCustomField"
          >
            <option value="">{{ $t('IRLANDES_UI.L_8c361e88b605') }}</option>
            <option
              v-for="option in customFieldOptions"
              :key="option.scope + ':' + option.key"
              :value="option.scope + ':' + option.key"
            >
              {{ option.name }} ({{
                option.scope === 'conversation_attribute'
                  ? 'Conversación'
                  : 'Contacto'
              }})
            </option>
          </select>
        </label>
        <label class="flex flex-col gap-1 text-sm">
          <span>{{ $t('IRLANDES_UI.L_547806a0827c') }}</span>
          <select
            v-if="
              selectedCustomField &&
              selectedCustomField.options &&
              selectedCustomField.options.length
            "
            :value="customFieldValue"
            :aria-label="$t('IRLANDES_UI.L_fa541673012f')"
            class="w-full rounded-lg border border-n-weak bg-n-alpha-1 px-3 py-2"
            @change="changeCustomValue"
          >
            <option value="">{{ $t('IRLANDES_UI.L_e9804afaf1d8') }}</option>
            <option
              v-for="option in selectedCustomField.options"
              :key="option.id ?? option.value"
              :value="option.id ?? option.value"
            >
              {{ option.name ?? option.label }}
            </option>
          </select>
          <input
            v-else
            type="text"
            :value="customFieldValue"
            :disabled="!selectedCustomField"
            maxlength="2000"
            :placeholder="$t('IRLANDES_UI.L_fa541673012f')"
            :aria-label="$t('IRLANDES_UI.L_fa541673012f')"
            class="w-full rounded-lg border border-n-weak bg-n-alpha-1 px-3 py-2 disabled:opacity-50"
            @input="changeCustomValue"
          />
        </label>
      </div>
      <div
        v-if="inputType === 'pipeline_stage' && !isMacro"
        class="grid w-full grid-cols-1 gap-3 sm:grid-cols-2"
      >
        <label class="flex flex-col gap-1 text-sm">
          <span>{{ $t('IRLANDES_UI.L_37e1c775f452') }}</span>
          <select
            :value="selectedPipeline"
            :aria-label="$t('IRLANDES_UI.L_c16f34015e38')"
            class="w-full rounded-lg border border-n-weak bg-n-alpha-1 px-3 py-2"
            @change="changePipeline"
          >
            <option value="">{{ $t('IRLANDES_UI.L_7f3adbb63924') }}</option>
            <option
              v-for="pipeline in pipelineOptions"
              :key="pipeline.id"
              :value="pipeline.id"
            >
              {{ pipeline.name }}
            </option>
          </select>
        </label>
        <label class="flex flex-col gap-1 text-sm">
          <span>{{ $t('IRLANDES_UI.L_a9d09b2d2c04') }}</span>
          <select
            :value="selectedStage"
            :disabled="!selectedPipeline"
            :aria-label="$t('IRLANDES_UI.L_caf2015eedd6')"
            class="w-full rounded-lg border border-n-weak bg-n-alpha-1 px-3 py-2 disabled:opacity-50"
            @change="changeStage"
          >
            <option value="">{{ $t('IRLANDES_UI.L_55b21d3dff69') }}</option>
            <option
              v-for="stage in pipelineStageOptions"
              :key="stage.id"
              :value="stage.id"
            >
              {{ stage.name }}
            </option>
          </select>
        </label>
      </div>
      <div v-if="inputType === 'first_message_mode' && !isMacro" class="w-full">
        <label class="flex flex-col gap-1 text-sm">
          <span>{{ $t('IRLANDES_UI.L_d63e7d386582') }}</span>
          <select
            :value="Array.isArray(action_params) ? action_params[0] || '' : ''"
            :aria-label="$t('IRLANDES_UI.L_c3227b1cc62d')"
            class="w-full rounded-lg border border-n-weak bg-n-alpha-1 px-3 py-2"
            @change="changeFirstMessageMode"
          >
            <option value="">{{ $t('IRLANDES_UI.L_96ea9b420d6d') }}</option>
            <option value="if_empty">
              {{ $t('IRLANDES_UI.L_b3d96f40f6e2') }}
            </option>
            <option value="overwrite">
              {{ $t('IRLANDES_UI.L_4514d444bd58') }}
            </option>
          </select>
        </label>
      </div>
      <div v-if="inputType === 'email'" class="flex items-center w-full gap-2">
        <NextInput
          v-model="action_params"
          type="text"
          size="sm"
          class="flex-1"
          :placeholder="$t('AUTOMATION.ACTION.EMAIL_INPUT_PLACEHOLDER')"
        />
        <NextButton
          sm
          faded
          slate
          class="flex-shrink-0 whitespace-nowrap"
          :label="$t('AUTOMATION.ACTION.INSERT_CONTACT_EMAIL')"
          @click="insertContactEmailToken"
        />
      </div>
      <AutomationActionTeamMessageInput
        v-else-if="inputType === 'team_message'"
        v-model="action_params"
        :teams="dropdownValues"
        :dropdown-max-height="dropdownMaxHeight"
      />
      <WootMessageEditor
        v-else-if="inputType === 'textarea'"
        v-model="castMessageVmodel"
        rows="4"
        enable-variables
        :placeholder="$t('AUTOMATION.ACTION.TEAM_MESSAGE_INPUT_PLACEHOLDER')"
        class="[&_.ProseMirror-menubar]:hidden px-3 py-1 bg-n-alpha-1 rounded-lg outline outline-1 outline-n-weak dark:outline-n-strong"
      />
    </div>
    <span v-if="errorMessage" class="text-sm text-n-ruby-11">
      {{ errorMessage }}
    </span>
  </li>
</template>
