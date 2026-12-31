"""Static checks for Arceus X-safe executor usage in the Android port."""
from pathlib import Path

root = Path(__file__).resolve().parent.parent
bundle = (root / 'endless runner.lua').read_text()
mobile = (root / 'mobile_runtime.luau').read_text()
builder = (root / 'gb_builder.lua').read_text()
runtime = (root / 'endless_runtime.luau').read_text()

# Arceus X docs list no setfpscap/getfpscap or fast-flag writers.
for banned in ('setfpscap(', 'getfpscap(', 'setfflag(', 'getfflag('):
    assert banned not in bundle, f'unsupported executor call in bundle: {banned}'
    assert banned not in mobile, f'unsupported executor call in mobile runtime: {banned}'

# filtergc is absent on Arceus X: every use must be feature-detected and pcall'd.
assert "if type(filtergc)~='function' then return nil end" in builder
assert "pcall(filtergc" in builder
for line in bundle.splitlines():
    if 'filtergc(' in line and 'pcall(filtergc' not in line:
        assert 'if type(filtergc)' in line, f'unchecked filtergc call: {line.strip()}'

# getconnections/getfenv idle suppression is optional and never required to run.
assert "if type(getconnections)~='function' or type(getfenv)~='function' then" in runtime
assert 'pcall(getconnections,signal)' in runtime
assert 'pcall(getfenv,fn)' in runtime

# Global bootstrap and webhook lookup must not assume getgenv exists.
assert "type(getgenv)=='function' and getgenv()" in runtime
assert "type(getgenv)=='function' and getgenv()" in (root / 'webhook_runtime.luau').read_text()

# Mobile performance path uses only replicated game properties and restores them.
assert 'SavedQualityLevel' in mobile and 'GlobalShadows' in mobile
assert 'DescendantAdded:Connect' not in mobile and ':Connect(' not in mobile
print('Arceus X compatibility checks passed: no fps/fflag hooks, guarded filtergc/getconnections/getfenv/getgenv')
