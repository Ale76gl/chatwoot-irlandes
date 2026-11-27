"""Merge only the files affected by this candidate into an isolated deployed source tree."""
import pathlib
import re
import subprocess
import sys
import tempfile

root, target = map(pathlib.Path, sys.argv[1:3])
base = sys.argv[3]
changes = subprocess.check_output(
    ['git', '-C', str(root), 'diff', '--name-only', base, 'HEAD', '--', 'app', 'lib'], text=True
).splitlines()

def remove_previous_origin(path, contents):
    if path.endswith('conditions_filter_service.rb'):
        return re.sub(r"    if attribute_key == 'message_origin'\n      expression = <<~SQL\.squish\n.*?\n    end\n\n", '', contents, flags=re.S)
    if path.endswith('automationHelper.js'):
        return re.sub(r"    message_origin: \[\n.*?\n    \],\n", '', contents, flags=re.S)
    if path.endswith('automation/constants.js'):
        return re.sub(r"      \{\n        key: 'message_origin',\n.*?\n      \},\n", '', contents, flags=re.S)
    if path.endswith('/automation.json'):
        return re.sub(r'^      "MESSAGE_ORIGIN": "[^"]+",\n', '', contents, flags=re.M)
    return contents

def replace_required(contents, old, new):
    if contents.count(old) != 1:
        raise RuntimeError(f'Unexpected deployed source around {old}')
    return contents.replace(old, new)

def overlapping_fields(name, deployed, patched):
    if name.endswith('message_builder.rb'):
        for old, new in [
            ('def initialize(user, conversation, params)', 'def initialize(user, conversation, params, api: nil)'),
            ('    @params = params', '    @params = params\n    @api = api'),
            ('      content_attributes: content_attributes.presence,', '      content_attributes: attributed_content.presence,'),
        ]:
            deployed = replace_required(deployed, old, new)
        start = patched.index('  def attributed_content')
        end = patched.index('  def process_attachments', start)
        return replace_required(deployed, '  def process_attachments', patched[start:end] + '  def process_attachments')
    if name.endswith('conditions_filter_service.rb'):
        deployed = remove_previous_origin(name, deployed)
        start = patched.index("    if attribute_key == 'message_origin'")
        marker = "    attribute_key = 'processed_message_content'"
        end = patched.index(marker, start)
        deployed = replace_required(deployed, marker, patched[start:end] + marker)
        old = 'return " #{tag_filter_query(query_hash, current_index)} " if attribute_key == \'labels\''
        deployed = replace_required(deployed, old, "return label_query_string(query_hash, current_index) if attribute_key == 'labels'")
        start = patched.index('  def label_query_string')
        end = patched.index('  def filter_config', start)
        return replace_required(deployed, '  def filter_config', patched[start:end] + '  def filter_config')
    return None

for name in changes:
    current = root / name
    original = subprocess.run(['git', '-C', str(root), 'show', f'{base}:{name}'], capture_output=True, text=True)
    destination = target / name
    destination.parent.mkdir(parents=True, exist_ok=True)
    if original.returncode:
        if destination.exists():
            raise RuntimeError(f'New file already exists in deployed source: {name}')
        destination.write_bytes(current.read_bytes())
        continue
    if name.endswith('automation_rule.rb') and 'message_origin' in destination.read_text():
        continue
    if name.endswith('filter_keys.yml') and 'message_origin:' in destination.read_text():
        continue
    combined = overlapping_fields(name, destination.read_text(), current.read_text())
    if combined is not None:
        destination.write_text(combined)
        continue
    with tempfile.TemporaryDirectory() as directory:
        directory = pathlib.Path(directory)
        deployed = directory / 'deployed'
        parent = directory / 'parent'
        deployed.write_text(remove_previous_origin(name, destination.read_text()))
        parent.write_text(original.stdout)
        merged = subprocess.run(['git', 'merge-file', '-p', '--diff3', str(deployed), str(parent), str(current)],
                                capture_output=True, text=True)
    if merged.returncode:
        raise RuntimeError(f'Merge conflict in {name}. Resolve in the isolated source tree before building')
    destination.write_text(merged.stdout)
