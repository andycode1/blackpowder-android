"""Ensure the runnable bundle contains the exact reviewed sources."""
from pathlib import Path
import re

root = Path(__file__).resolve().parent.parent
source = (root / 'endless runner.lua').read_text()
parts = {key: value for key, _, value in re.findall(r'parts\.(\w+)=\[(=+)\[(.*?)\]\2\]', source, re.S)}
expected = {'mobile': 'mobile_runtime.luau', 'webhook': 'webhook_runtime.luau', 'care': 'gb_team_care.lua', 'builder': 'gb_builder.lua', 'loader': 'sapper loader.lua', 'motion': 'gb_navigation.lua', 'policy': 'endless_policy.luau', 'runtime': 'endless_runtime.luau'}
assert set(parts) == set(expected)
for key, filename in expected.items():
    assert parts[key] == (root / filename).read_text(), f'stale embedded {filename}'
print('Endless bundle source snapshots match')
