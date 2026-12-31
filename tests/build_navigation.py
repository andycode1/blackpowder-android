"""Build a standalone navigation controller with the reviewed pure core."""
from pathlib import Path

root = Path(__file__).resolve().parent.parent
runtime = (root / 'navigation_runtime.luau').read_text()
core = (root / 'navigation_core.luau').read_text()
assert runtime.count('-- NAVIGATION_CORE') == 1
(root / 'gb_navigation.lua').write_text(runtime.replace('-- NAVIGATION_CORE', 'local Core=(function()\n' + core + '\nend)()'))
