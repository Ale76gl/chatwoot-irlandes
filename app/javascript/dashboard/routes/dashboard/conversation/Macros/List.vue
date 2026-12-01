<script setup>
import { onMounted, ref, computed } from 'vue';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMacroExecution } from 'dashboard/composables/useMacroExecution';
import { useOrderedMacros } from 'dashboard/composables/useOrderedMacros';

import Draggable from 'vuedraggable';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import MacroItem from './MacroItem.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import ConversationResolveAttributesModal from 'dashboard/components-next/ConversationWorkflow/ConversationResolveAttributesModal.vue';

const props = defineProps({
  conversationId: {
    type: [Number, String],
    required: true,
  },
});

const store = useStore();
const { accountScopedUrl } = useAccount();
const { orderedMacros } = useOrderedMacros();
const {
  executingMacroId,
  execute,
  submitPendingAttributes,
  dismissPendingAttributes,
} = useMacroExecution();

const dragging = ref(false);
const macroGroups = ref([]);
const selectedGroupId = ref('all');
const filteredMacros = computed(() =>
  orderedMacros.value.filter(
    macro =>
      selectedGroupId.value === 'all' ||
      (selectedGroupId.value === 'none'
        ? !macro.irlandes_macro_group_id
        : macro.irlandes_macro_group_id === Number(selectedGroupId.value))
  )
);
const resolveAttributesModalRef = ref(null);

const macros = useMapGetter('macros/getMacros');
const uiFlags = useMapGetter('macros/getUIFlags');

const onDragEnd = () => {
  dragging.value = false;
};

const onExecuteMacro = macro => {
  const pending = execute(macro, props.conversationId);
  if (pending) {
    resolveAttributesModalRef.value?.open(
      pending.missing,
      pending.customAttributes
    );
  }
};

onMounted(() => {
  store.dispatch('macros/get');
  const accountId = window.location.pathname.split('/')[3];
  window.axios
    .get(`/api/v1/accounts/${accountId}/irlandes_macro_groups`)
    .then(({ data }) => {
      macroGroups.value = data.payload || [];
    })
    .catch(() => {
      macroGroups.value = [];
    });
});
</script>

<template>
  <div>
    <div v-if="!uiFlags.isFetching && !macros.length" class="p-3">
      <p class="flex flex-col items-center justify-center h-full">
        {{ $t('MACROS.LIST.404') }}
      </p>
      <router-link :to="accountScopedUrl('settings/macros')">
        <NextButton
          faded
          xs
          icon="i-lucide-plus"
          class="mt-1"
          :label="$t('MACROS.HEADER_BTN_TXT')"
        />
      </router-link>
    </div>
    <div
      v-if="uiFlags.isFetching"
      class="flex items-center gap-2 justify-center p-6 text-n-slate-12"
    >
      <span class="text-sm">{{ $t('MACROS.LOADING') }}</span>
      <Spinner class="size-5" />
    </div>
    <div v-if="macros.length" class="flex items-center gap-2 px-3 py-2">
      <label for="irlandes-macro-pane-group" class="text-sm text-n-slate-11">{{
        $t('IRLANDES_UI.L_399b037dab0f')
      }}</label>
      <select
        id="irlandes-macro-pane-group"
        v-model="selectedGroupId"
        class="min-w-0 flex-1 rounded-md bg-n-solid-1 border border-n-weak p-2 text-sm text-n-slate-12"
      >
        <option value="all">{{ $t('IRLANDES_UI.L_4ec9ff43de27') }}</option>
        <option value="none">{{ $t('IRLANDES_UI.L_6d46f325f555') }}</option>
        <option
          v-for="group in macroGroups"
          :key="group.id"
          :value="String(group.id)"
        >
          {{ group.name }}
        </option>
      </select>
    </div>
    <Draggable
      v-if="!uiFlags.isFetching && macros.length && selectedGroupId === 'all'"
      v-model="orderedMacros"
      class="p-1"
      animation="200"
      ghost-class="ghost"
      handle=".drag-handle"
      item-key="id"
      @start="dragging = true"
      @end="onDragEnd"
    >
      <template #item="{ element }">
        <MacroItem
          :key="element.id"
          :macro="element"
          :is-executing="executingMacroId === element.id"
          @execute="onExecuteMacro(element)"
        />
      </template>
    </Draggable>
    <div
      v-if="!uiFlags.isFetching && macros.length && selectedGroupId !== 'all'"
      class="p-1"
    >
      <MacroItem
        v-for="macro in filteredMacros"
        :key="macro.id"
        :macro="macro"
        :is-executing="executingMacroId === macro.id"
        @execute="onExecuteMacro(macro)"
      />
      <p v-if="!filteredMacros.length" class="p-3 text-sm text-n-slate-11">
        {{ $t('IRLANDES_UI.L_0c074130bb7b') }}
      </p>
    </div>
    <ConversationResolveAttributesModal
      ref="resolveAttributesModalRef"
      @submit="submitPendingAttributes"
      @close="dismissPendingAttributes"
    />
  </div>
</template>

<style scoped lang="scss">
.ghost {
  @apply opacity-50 bg-n-slate-3 dark:bg-n-slate-9;
}
</style>
