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
