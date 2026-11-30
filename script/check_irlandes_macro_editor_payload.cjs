// Offline regression: execute the actual serialization code from the Vue
// editor so switching between reply and URL cannot persist incompatible fields.
const fs = require('node:fs');
const assert = require('node:assert/strict');
const source = fs.readFileSync('app/javascript/dashboard/components/widgets/IrlandesMacroInteractiveEditor.vue', 'utf8');
const match = source.match(/const update = patch => \{[\s\S]*?\n\};/);
assert(match, 'Missing editor serializer');
const compile = new Function('parsed', 'emit', `${match[0]}\nreturn update;`);
const outputs = [];
const emit = (name, value) => { assert.equal(name, 'update:modelValue'); outputs.push(JSON.parse(value[0])); };
const parsed = { value: { mode:'reply',text:'Hola',buttons:[{title:'Si',value:'yes'}],url:'https://example.com',url_label:'Ver catalogo',media_blob_id:'123' } };
const update = compile(parsed, emit);
update({ text:'Presupuesto' });
assert.deepEqual(outputs.pop(), { mode:'reply',text:'Presupuesto',buttons:[{title:'Si',value:'yes'}],media_blob_id:'123' });
update({ media_blob_id:undefined });
assert.deepEqual(outputs.pop(), { mode:'reply',text:'Hola',buttons:[{title:'Si',value:'yes'}] });
update({ mode:'url' });
assert.deepEqual(outputs.pop(), { mode:'url',text:'Hola',url:'https://example.com',url_label:'Ver catalogo' });
parsed.value.mode = 'url';
update({ url_label:'Abrir' });
assert.deepEqual(outputs.pop(), { mode:'url',text:'Hola',url:'https://example.com',url_label:'Abrir' });
console.log('MACRO_EDITOR_SERIALIZATION_PASS 4 regression scenarios');
