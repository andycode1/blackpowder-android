"""Check loader components and lifecycle, including its independent Kiara revision."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / 'sapper loader.lua').read_text()
features = {
    'gb_visuals.lua': ('visuals', 'GBVisuals'),
    'gb_auto_repair.lua': ('build', 'GBAutoRepair'),
    'gb_auto_shove_animated.lua': ('parry', 'GBAutoShove'),
    'gb_kill_aura.lua': ('aura', 'GBKillAura'),
}
for filename, (name, key) in features.items():
    begin = f'-- BEGIN EMBEDDED {filename}\n'
    end = f'\n-- END EMBEDDED {filename}\n'
    embedded = source.split(begin, 1)[1].split(end, 1)[0]
    if name == 'aura':
        assert "version='2.5'" in embedded, 'loader-specific aura version missing'
        assert "revision='shared-rendered-target-facing'" in embedded
        assert "bomberDetectionRange=35" in embedded, 'loader-specific aura copy is stale'
    else:
        assert embedded == (root / filename).read_text(), f'{filename} bundle is stale'
    stub = f'''local env = getgenv()
if env.fail == '{name}' then error('synthetic startup failure') end
local previous = env.{key}
if previous then previous.destroy() end
local component = {{destroyCalls = 0}}
function component.destroy()
    component.destroyCalls += 1
    if env.{key} == component then env.{key} = nil end
end
env.{key} = component'''
    source = source.replace(begin + embedded + end, stub + "\n", 1)

checks = '''
runLoader()
local first = env.SapperLoader
assert(first.ready and first.components.visuals and first.components.build and first.components.parry and first.components.aura)
runLoader()
local second = env.SapperLoader
assert(first.stopped and second ~= first)
for _, component in pairs(first.components) do assert(component.destroyCalls == 1) end
local newer = {destroy = function() error('must not destroy independently replaced component') end}
env.GBAutoRepair = newer
second.destroy()
assert(env.GBAutoRepair == newer, 'unload destroyed a newer independently loaded component')
assert(not env.SapperLoader and second.stopped)
second.destroy()
assert(second.components.visuals.destroyCalls == 1, 'unload was not idempotent')
env.GBAutoRepair = nil
env.fail = 'build'
runLoader()
local partial = env.SapperLoader
assert(not partial.ready and partial.errors.build and not partial.components.build)
assert(partial.components.visuals and partial.components.parry and partial.components.aura, 'one failure stopped remaining features')
partial.destroy()
assert(not env.GBVisuals and not env.GBAutoShove and not env.GBKillAura)
print('PASS: loader embedding, startup, re-execution, ownership-aware cleanup, partial failure')
'''
program = '''local env = {}
local function getgenv() return env end
local function warn() end
local function runLoader()
''' + source + '\nend\n' + checks
with tempfile.TemporaryDirectory(prefix='sapper-loader-test-') as directory:
    path = Path(directory) / 'loader.luau'
    path.write_text(program)
    subprocess.run(['luau', str(path)], check=True)
