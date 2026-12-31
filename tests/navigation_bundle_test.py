"""Verify embedded sources and prohibit the old rotation/position overrides."""
from pathlib import Path
import re

root = Path(__file__).resolve().parent.parent
runtime = (root / 'navigation_runtime.luau').read_text()
core = (root / 'navigation_core.luau').read_text()
bundle = (root / 'gb_navigation.lua').read_text()
expected = runtime.replace('-- NAVIGATION_CORE', 'local Core=(function()\n' + core + '\nend)()')
assert bundle == expected, 'stale navigation bundle'
assert not re.search(r'\broot\.CFrame\s*=', runtime), 'navigation must not force character rotation or position'
assert not re.search(r'\.AssemblyLinearVelocity\s*=', runtime), 'navigation must use ordinary humanoid movement'
assert 'AlignOrientation' not in runtime, 'navigation must use native character rotation'
assert not re.search(r'\.AutoRotate\s*=', runtime), 'navigation must preserve game rotation ownership'
print('Navigation bundle matches; no forced CFrame or velocity writes')
