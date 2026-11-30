<script setup>
import { computed, ref } from 'vue';
import { useStore } from 'dashboard/composables/store';

const props = defineProps({ modelValue: { type: Array, default: () => [] } });
const emit = defineEmits(['update:modelValue']);
const store = useStore();
const fallback = { mode: 'reply', text: '', buttons: [{ title: '', value: '' }], url: '', url_label: 'Ver catálogo' };
const parsed = computed(() => {
  try {
    const input = JSON.parse(props.modelValue?.[0] || '{}');
    return typeof input === 'object' && input && !Array.isArray(input)
      ? { ...fallback, ...input }
      : fallback;
  } catch {
    return fallback;
  }
});
const uploading = ref(false);
const uploadError = ref('');
const update = patch => {
  const next = { ...parsed.value, ...patch };
  const serialized = next.mode === 'reply'
    ? { mode: 'reply', text: next.text, buttons: next.buttons,
        ...(next.media_blob_id ? { media_blob_id: next.media_blob_id } : {}) }
    : { mode: 'url', text: next.text, url: next.url, url_label: next.url_label };
  emit('update:modelValue', [JSON.stringify(serialized)]);
};
const setButton = (index, key, value) => {
  const buttons = parsed.value.buttons.map((button, i) =>
    i === index ? { ...button, [key]: value } : button
  );
  update({ buttons });
};
const addButton = () => {
  if (parsed.value.buttons.length >= 3) return;
  update({ buttons: [...parsed.value.buttons, { title: '', value: '' }] });
};
const removeButton = index => {
  update({ buttons: parsed.value.buttons.filter((_, i) => i !== index) });
};
const changeMode = mode => update({ mode, media_blob_id: undefined });
const upload = async event => {
  const file = event.target.files?.[0];
  if (!file || !['image/', 'video/'].some(prefix => file.type.startsWith(prefix))) {
    uploadError.value = 'Elegí una imagen o un video.';
    return;
  }
  uploading.value = true;
  uploadError.value = '';
  try {
    const signed = await store.dispatch('automations/uploadAttachment', file);
    update({ media_blob_id: signed });
  } catch {
    uploadError.value = 'No se pudo subir el archivo.';
  } finally {
    uploading.value = false;
  }
};
</script>

<template>
  <section class="mt-3 flex flex-col gap-3 rounded-lg border border-n-weak p-3">
    <label class="text-sm font-medium" for="irlandes-macro-mode">Botones de WhatsApp</label>
    <select
      id="irlandes-macro-mode"
      :value="parsed.mode"
      class="rounded border border-n-weak bg-n-background p-2 text-sm"
      @change="changeMode($event.target.value)"
    >
      <option value="reply">Botones de respuesta</option>
      <option value="url">Botón URL (solo texto)</option>
    </select>
    <label class="text-sm font-medium">Texto del mensaje</label>
    <textarea
      :value="parsed.text"
      maxlength="1024"
      rows="3"
      class="w-full rounded border border-n-weak bg-n-background p-2"
      placeholder="Escribí el mensaje que verá el cliente"
      @input="update({ text: $event.target.value })"
    />
    <template v-if="parsed.mode === 'reply'">
      <div v-for="(button, i) in parsed.buttons" :key="i" class="flex flex-wrap items-center gap-2">
        <input
          :value="button.title"
          maxlength="20"
          class="min-w-36 flex-1 rounded border border-n-weak bg-n-background p-2"
          :placeholder="`Botón ${i + 1}`"
          @input="setButton(i, 'title', $event.target.value)"
        />
        <input
          :value="button.value"
          maxlength="256"
          class="min-w-36 flex-1 rounded border border-n-weak bg-n-background p-2"
          placeholder="Valor del botón"
          @input="setButton(i, 'value', $event.target.value)"
        />
        <button type="button" class="rounded p-2 text-n-ruby-9" @click="removeButton(i)">Quitar</button>
      </div>
      <button
        v-if="parsed.buttons.length < 3"
        type="button"
        class="self-start rounded border border-n-weak p-2 text-sm"
        @click="addButton"
      >Agregar botón</button>
      <label class="text-sm font-medium">Imagen o video (opcional)</label>
      <input type="file" accept="image/*,video/*" :disabled="uploading" @change="upload" />
      <p v-if="parsed.media_blob_id" class="text-xs text-n-teal-10">Adjunto seleccionado</p>
      <p v-if="uploadError" class="text-xs text-n-ruby-10">{{ uploadError }}</p>
      <button v-if="parsed.media_blob_id" type="button" class="self-start text-xs" @click="update({ media_blob_id: undefined })">Quitar adjunto</button>
    </template>
    <template v-else>
      <label class="text-sm font-medium">Texto del botón URL</label>
      <input :value="parsed.url_label" maxlength="20" class="rounded border border-n-weak bg-n-background p-2" @input="update({ url_label: $event.target.value })" />
      <label class="text-sm font-medium">Enlace HTTPS</label>
      <input :value="parsed.url" type="url" class="rounded border border-n-weak bg-n-background p-2" placeholder="https://..." @input="update({ url: $event.target.value })" />
      <p class="text-xs text-n-slate-10">Para imagen o video con botón URL utilizá una plantilla aprobada de Meta.</p>
    </template>
    <p class="text-xs text-n-slate-10">WhatsApp admite hasta 3 respuestas rápidas, de 20 caracteres cada una. Solo dentro de la ventana de atención.</p>
  </section>
</template>
