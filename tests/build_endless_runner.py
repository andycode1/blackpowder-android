"""Build a standalone runner with exact snapshots of its local sources."""
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parent.parent
subprocess.run(['python3',str(root/'tests/build_builder.py')],check=True)
sources = {
    'mobile': 'mobile_runtime.luau', 'webhook': 'webhook_runtime.luau',
    'care': 'gb_team_care.lua', 'builder': 'gb_builder.lua', 'loader': 'sapper loader.lua',
    'motion': 'gb_navigation.lua',
    'policy': 'endless_policy.luau',
    'runtime': 'endless_runtime.luau',
}
chunks = ['-- Endless runner: reassess departure from wave 22; prefer lowest eligible wave (0-20).\nlocal parts={}\n']
for key, filename in sources.items():
    value = (root / filename).read_text()
    equals = '===='
    while ']' + equals + ']' in value:
        equals += '='
    chunks.append(f'-- BEGIN PART {filename}\nparts.{key}=[{equals}[{value}]{equals}]\n-- END PART {filename}\n')
chunks.append("local env=(type(getgenv)=='function' and getgenv()) or _G\nlocal carry=env.__GBEndlessResume\nenv.__GBEndlessResume=nil\nreturn assert(loadstring(parts.runtime))()(parts,carry)\n")
(root / 'endless runner.lua').write_text(''.join(chunks))
