"""Static checks for Arceus X-safe executor usage in the Android port."""
from pathlib import Path

root = Path(__file__).resolve().parent.parent
bundle = (root / 'endless runner.lua').read_text()
mobile = (root / 'mobile_runtime.luau').read_text()
builder = (root / 'gb_builder.lua').read_text()
runtime = (root / 'endless_runtime.luau').read_text()

# Arceus X docs document setfpscap/getfpscap; fast-flag writers are avoided.
for banned in ('setfflag(', 'getfflag('):
    assert banned not in bundle, f'unsupported executor call in bundle: {banned}'
    assert banned not in mobile, f'unsupported executor call in mobile runtime: {banned}'
assert 'pcall(setfpscap,60)' in mobile and 'pcall(getfpscap)' in mobile
assert 'pcall(setfpscap,oldFpsCap)' in mobile

# filtergc is absent on Arceus X: every use must be feature-detected and pcall'd.
assert "if type(filtergc)~='function' then return nil end" in builder
assert "pcall(filtergc" in builder
for line in bundle.splitlines():
    if 'filtergc(' in line and 'pcall(filtergc' not in line:
        assert 'if type(filtergc)' in line, f'unchecked filtergc call: {line.strip()}'

# Idle suppression uses only documented Arceus X functions.
assert 'getfenv(' not in runtime, 'getfenv is not in the Arceus X API'
assert 'getfenv(' not in bundle, 'getfenv is not in the Arceus X API'
assert 'syn' not in runtime and 'syn' not in (root / 'webhook_runtime.luau').read_text()
assert 'getscriptenvs' in runtime and 'gettenv' in runtime and 'getconnections' in runtime
assert 'pcall(gettenv,connection.Thread)' in runtime

# Global bootstrap and webhook lookup must not assume getgenv exists.
assert "type(getgenv)=='function' and getgenv()" in runtime
assert "type(getgenv)=='function' and getgenv()" in (root / 'webhook_runtime.luau').read_text()
assert 'setfpscap' in mobile and 'getfpscap' in mobile

# Mobile performance path uses only replicated game properties and restores them.
assert 'SavedQualityLevel' in mobile and 'GlobalShadows' in mobile
assert 'DescendantAdded:Connect' not in mobile and ':Connect(' not in mobile
print('Arceus X compatibility checks passed: documented API only, no fflag hooks, no getfenv/syn assumptions')
