<script setup>
import { useAlert } from 'dashboard/composables';
import { picoSearch } from '@chatwoot/pico-search';
import MacrosTableRow from './MacrosTableRow.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStoreGetters, useStore } from 'dashboard/composables/store';
import Button from 'dashboard/components-next/button/Button.vue';
import { BaseTable } from 'dashboard/components-next/table';
import { useAdmin } from 'dashboard/composables/useAdmin';

const getters = useStoreGetters();
const store = useStore();
const { t } = useI18n();
const { isAdmin } = useAdmin();

const showDeleteConfirmationPopup = ref(false);
const selectedMacro = ref({});
const searchQuery = ref('');
const macroGroups = ref([]);
const selectedGroupId = ref('all');
const groupsLoading = ref(false);
const groupApiUrl = computed(
  () =>
    `/api/v1/accounts/${window.location.pathname.split('/')[3]}/irlandes_macro_groups`
);
const loadGroups = async () => {
  groupsLoading.value = true;
  try {
    const { data } = await window.axios.get(groupApiUrl.value);
    macroGroups.value = data.payload || [];
  } catch {
    useAlert('No se pudieron cargar los grupos de macros');
  } finally {
    groupsLoading.value = false;
  }
};
const createGroup = async () => {
  const name = window.prompt('Nombre del nuevo grupo de macros');
  if (name === null || !name.trim()) return;
  if (
    macroGroups.value.some(
      g => g.name.toLocaleLowerCase() === name.trim().toLocaleLowerCase()
    )
  ) {
    useAlert('Ya existe un grupo con ese nombre');
    return;
  }
  try {
    const position = macroGroups.value.length;
    await window.axios.post(groupApiUrl.value, {
      macro_group: { name: name.trim(), position },
    });
    await loadGroups();
  } catch {
    useAlert('No se pudo crear el grupo. Revisá el nombre o los permisos');
  }
};
const renameGroup = async () => {
  const id = Number(selectedGroupId.value);
  const group = macroGroups.value.find(g => g.id === id);
  if (!group) return;
  const name = window.prompt('Nuevo nombre del grupo', group.name);
  if (name === null || !name.trim() || name.trim() === group.name) return;
  try {
    await window.axios.patch(`${groupApiUrl.value}/${id}`, {
      macro_group: { name: name.trim() },
    });
    await loadGroups();
  } catch {
    useAlert('No se pudo renombrar el grupo');
  }
};
const deleteGroup = async () => {
  const id = Number(selectedGroupId.value);
  const group = macroGroups.value.find(g => g.id === id);
  if (
    !group ||
    !window.confirm(
      `¿Eliminar el grupo "${group.name}"? Las macros no se eliminan: quedan Sin grupo.`
    )
  )
    return;
  try {
    await window.axios.delete(`${groupApiUrl.value}/${id}`);
    selectedGroupId.value = 'none';
    await loadGroups();
  } catch {
    useAlert('No se pudo eliminar el grupo');
  }
};
const moveMacro = async (macro, newGroupId) => {
  if (
    macro.irlandes_macro_group_id === (newGroupId ? Number(newGroupId) : null)
  )
    return;
  try {
    // Send no actions: only update the folder; Chatwoot preserves existing action data.
    await store.dispatch('macros/update', {
      id: macro.id,
      irlandes_macro_group_id: newGroupId ? Number(newGroupId) : null,
    });
    await loadGroups();
  } catch {
    useAlert('No se pudo cambiar el grupo de la macro');
  }
};

const records = computed(() => getters['macros/getMacros'].value);
const uiFlags = computed(() => getters['macros/getUIFlags'].value);

const filteredRecords = computed(() => {
  const query = searchQuery.value.trim();
  const found = query
    ? picoSearch(records.value, query, ['name'])
    : records.value;
  return found.filter(
    macro =>
      selectedGroupId.value === 'all' ||
      (selectedGroupId.value === 'none'
        ? !macro.irlandes_macro_group_id
        : macro.irlandes_macro_group_id === Number(selectedGroupId.value))
  );
});

const deleteMessage = computed(() => ` ${selectedMacro.value.name}?`);

onMounted(() => {
  store.dispatch('macros/get');
  loadGroups();
});

const deleteMacro = async id => {
  try {
    await store.dispatch('macros/delete', id);
    useAlert(t('MACROS.DELETE.API.SUCCESS_MESSAGE'));
  } catch (error) {
    useAlert(t('MACROS.DELETE.API.ERROR_MESSAGE'));
  }
};

const openDeletePopup = response => {
  showDeleteConfirmationPopup.value = true;
  selectedMacro.value = response;
};

const closeDeletePopup = () => {
  showDeleteConfirmationPopup.value = false;
};

const confirmDeletion = () => {
  closeDeletePopup();
  deleteMacro(selectedMacro.value.id);
};

const tableHeaders = computed(() => {
  return [
    t('MACROS.LIST.TABLE_HEADER.NAME'),
    t('MACROS.IRLANDES_GROUPS.COLUMN'),
    t('MACROS.LIST.TABLE_HEADER.CREATED BY'),
    t('MACROS.LIST.TABLE_HEADER.LAST_UPDATED_BY'),
    t('MACROS.LIST.TABLE_HEADER.VISIBILITY'),
    t('MACROS.LIST.TABLE_HEADER.ACTIONS'),
  ];
});
</script>

<template>
  <SettingsLayout
    :no-records-message="$t('MACROS.LIST.404')"
    :no-records-found="!records.length"
    :is-loading="uiFlags.isFetching"
    :loading-message="$t('MACROS.LOADING')"
    feature-name="macros"
  >
    <template #header>
      <BaseSettingsHeader
        v-model:search-query="searchQuery"
        :title="$t('MACROS.HEADER')"
        :description="$t('MACROS.DESCRIPTION')"
        :link-text="$t('MACROS.LEARN_MORE')"
        :search-placeholder="$t('MACROS.SEARCH_PLACEHOLDER')"
        feature-name="macros"
      >
        <template v-if="records?.length" #count>
          <span class="text-body-main text-n-slate-11">
            {{ $t('MACROS.COUNT', { n: records.length }) }}
          </span>
        </template>
        <template #actions>
          <router-link :to="{ name: 'macros_new' }">
            <Button :label="$t('MACROS.HEADER_BTN_TXT')" size="sm" />
          </router-link>
        </template>
      </BaseSettingsHeader>
    </template>
    <template #body>
      <div
        class="flex flex-wrap items-center gap-2 mb-4 rounded-lg border border-n-weak p-3"
      >
        <label
          for="irlandes-macro-group-filter"
          class="text-sm font-medium text-n-slate-12"
        >
          {{ $t('MACROS.IRLANDES_GROUPS.LABEL') }}
        </label>
        <select
          id="irlandes-macro-group-filter"
          v-model="selectedGroupId"
          :disabled="groupsLoading"
          class="min-w-44 rounded-md border border-n-weak bg-n-solid-1 text-n-slate-12 p-2 text-sm"
        >
          <option value="all">{{ $t('MACROS.IRLANDES_GROUPS.ALL') }}</option>
          <option value="none">{{ $t('MACROS.IRLANDES_GROUPS.NONE') }}</option>
          <option
            v-for="group in macroGroups"
            :key="group.id"
            :value="String(group.id)"
          >
            {{ group.name }} ({{ group.macro_count }})
          </option>
        </select>
        <button
          v-if="isAdmin"
          type="button"
          class="px-3 py-2 rounded-md bg-n-brand text-white text-sm"
          @click="createGroup"
        >
          {{ $t('MACROS.IRLANDES_GROUPS.NEW') }}
        </button>
        <button
          v-if="isAdmin && !['all', 'none'].includes(selectedGroupId)"
          type="button"
          class="px-3 py-2 border border-n-weak rounded-md text-sm"
          @click="renameGroup"
        >
          {{ $t('MACROS.IRLANDES_GROUPS.RENAME') }}
        </button>
        <button
          v-if="isAdmin && !['all', 'none'].includes(selectedGroupId)"
          type="button"
          class="px-3 py-2 border border-n-weak rounded-md text-sm"
          @click="deleteGroup"
        >
          {{ $t('MACROS.IRLANDES_GROUPS.DELETE') }}
        </button>
      </div>
      <div
        v-if="isAdmin && filteredRecords.length"
        class="mb-2 text-sm text-n-slate-11"
      >
        {{ $t('MACROS.IRLANDES_GROUPS.HELP') }}
      </div>
      <BaseTable
        :headers="tableHeaders"
        :items="filteredRecords"
        :no-data-message="
          searchQuery ? $t('MACROS.NO_RESULTS') : $t('MACROS.LIST.404')
        "
      >
        <template #row="{ items }">
          <MacrosTableRow
            v-for="macro in items"
            :key="macro.id"
            :macro="macro"
            :can-manage-public-macros="isAdmin"
            :macro-groups="macroGroups"
            @change-group="id => moveMacro(macro, id)"
            @delete="openDeletePopup(macro)"
          />
        </template>
      </BaseTable>
      <woot-delete-modal
        v-model:show="showDeleteConfirmationPopup"
        :on-close="closeDeletePopup"
        :on-confirm="confirmDeletion"
        :title="$t('LABEL_MGMT.DELETE.CONFIRM.TITLE')"
        :message="$t('MACROS.DELETE.CONFIRM.MESSAGE')"
        :message-value="deleteMessage"
        :confirm-text="$t('MACROS.DELETE.CONFIRM.YES')"
        :reject-text="$t('MACROS.DELETE.CONFIRM.NO')"
      />
    </template>
  </SettingsLayout>
</template>
