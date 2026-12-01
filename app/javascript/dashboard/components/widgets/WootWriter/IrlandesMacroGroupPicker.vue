<script setup>
import { computed, ref, watch } from 'vue';
import { vOnClickOutside } from '@vueuse/components';
import { useStore, useMapGetter } from 'dashboard/composables/store';

const props = defineProps({
  disabled: { type: Boolean, default: false },
  conversationId: { type: Number, default: null },
});
const emit = defineEmits(['executeMacro']);
const store = useStore();
const macros = useMapGetter('macros/getMacros');
const groups = ref([]);
const open = ref(false);
const selected = ref(null);
const loading = ref(false);
const search = ref('');
const visibleMacros = computed(() =>
  (macros.value || []).filter(macro => {
    const belongs =
      selected.value === 'none'
        ? !macro.irlandes_macro_group_id
        : selected.value === 'all'
          ? true
          : Number(macro.irlandes_macro_group_id) === selected.value;
    return (
      belongs &&
      (!search.value.trim() ||
        macro.name
          .toLocaleLowerCase()
          .includes(search.value.trim().toLocaleLowerCase()))
    );
  })
);
const close = () => {
  open.value = false;
  selected.value = null;
};
const toggle = async () => {
  if (props.disabled) return;
  if (open.value) {
    close();
    return;
  }
  open.value = true;
  selected.value = null;
  search.value = '';
  loading.value = true;
  try {
    await store.dispatch('macros/get');
    if (!open.value) return;
    const accountId = window.location.pathname.split('/')[3];
    const { data } = await window.axios.get(
      `/api/v1/accounts/${accountId}/irlandes_macro_groups`
    );
    if (open.value) groups.value = data.payload || [];
  } catch {
    groups.value = [];
  } finally {
    loading.value = false;
  }
};
const choose = macro => {
  // Reuse ReplyBox's existing macro execution flow and pending attribute modal.
  emit('executeMacro', macro);
  close();
};
watch(() => props.conversationId, close);
</script>

<template>
  <div v-on-click-outside="close" class="relative shrink-0">
    <button
      type="button"
      :disabled="disabled"
      class="h-8 px-3 flex items-center gap-1.5 rounded-full text-sm font-medium border border-n-weak text-n-slate-12 hover:bg-n-alpha-2 disabled:opacity-50"
      :aria-expanded="open"
      aria-haspopup="menu"
      @click="toggle"
    >
      <span aria-hidden="true">⚡</span> Macros
      <span class="text-n-slate-10">⌄</span>
    </button>
    <div
      v-if="open"
      role="menu"
      class="absolute z-[100] left-0 bottom-full mb-2 w-[min(330px,85vw)] max-h-[calc(100dvh-88px)] flex flex-col rounded-xl border border-n-weak bg-n-solid-1 shadow-xl overflow-hidden"
    >
      <div class="flex items-center gap-2 border-b border-n-weak px-3 py-2">
        <button
          v-if="selected !== null"
          type="button"
          class="text-sm px-2 py-1 hover:bg-n-alpha-2 rounded-md"
          @click="
            selected = null;
            search = '';
          "
        >
          ← Grupos
        </button>
        <strong v-else class="text-sm">Grupos de macros</strong>
        <strong v-if="selected !== null" class="truncate text-sm">
          {{
            selected === 'none'
              ? 'Sin grupo'
              : selected === 'all'
                ? 'Todas'
                : groups.find(g => g.id === selected)?.name
          }}
        </strong>
        <button
          type="button"
          aria-label="Cerrar macros"
          class="ml-auto text-n-slate-11 text-lg"
          @click="close"
        >
          ×
        </button>
      </div>
      <div v-if="loading" class="p-4 text-sm text-n-slate-11">
        Cargando macros…
      </div>
      <Transition v-else name="irlandes-macro-slide" mode="out-in">
        <div
          v-if="selected === null"
          key="groups"
          class="overflow-y-auto max-h-[min(320px,calc(100dvh-160px))] p-1"
        >
          <button
            v-for="group in groups"
            :key="group.id"
            type="button"
            class="w-full px-3 py-2.5 flex items-center gap-2 rounded-lg text-sm text-left hover:bg-n-alpha-2"
            @click="selected = group.id"
          >
            <span>📁</span><span class="flex-1 truncate">{{ group.name }}</span><span>›</span>
          </button>
          <button
            type="button"
            class="w-full px-3 py-2.5 flex items-center gap-2 rounded-lg text-sm text-left hover:bg-n-alpha-2"
            @click="selected = 'none'"
          >
            <span>📂</span><span class="flex-1">Sin grupo</span><span>›</span>
          </button>
          <button
            type="button"
            class="w-full px-3 py-2.5 flex items-center gap-2 rounded-lg text-sm text-left hover:bg-n-alpha-2"
            @click="selected = 'all'"
          >
            <span>⚡</span><span class="flex-1">Todas las macros</span><span>›</span>
          </button>
        </div>
        <div v-else key="macros" class="p-2 min-h-0 flex flex-col">
          <input
            v-model="search"
            type="search"
            placeholder="Buscar macro…"
            class="w-full mb-1 rounded-md border border-n-weak bg-n-solid-1 p-2 text-sm"
          />
          <div class="overflow-y-auto max-h-[min(288px,calc(100dvh-200px))]">
            <button
              v-for="macro in visibleMacros"
              :key="macro.id"
              type="button"
              class="w-full px-3 py-2.5 text-sm text-left flex gap-2 rounded-lg hover:bg-n-alpha-2"
              @click="choose(macro)"
            >
              <span>⚡</span><span class="truncate">{{ macro.name }}</span>
            </button>
            <p v-if="!visibleMacros.length" class="text-sm text-n-slate-11 p-3">
              No hay macros en este grupo.
            </p>
          </div>
        </div>
      </Transition>
    </div>
  </div>
</template>

<style scoped>
.irlandes-macro-slide-enter-active,
.irlandes-macro-slide-leave-active {
  transition:
    opacity 120ms ease,
    transform 120ms ease;
}
.irlandes-macro-slide-enter-from {
  opacity: 0;
  transform: translateX(14px);
}
.irlandes-macro-slide-leave-to {
  opacity: 0;
  transform: translateX(-14px);
}
@media (prefers-reduced-motion: reduce) {
  .irlandes-macro-slide-enter-active,
  .irlandes-macro-slide-leave-active {
    transition: none;
  }
}
</style>
