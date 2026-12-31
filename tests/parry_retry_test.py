"""Regression checks for unsent counter retries and stale attack generations."""
from pathlib import Path
import subprocess
import tempfile
root=Path(__file__).resolve().parents[1]
source=(root/'gb_auto_shove_animated.lua').read_text()
book=source.split('-- BEGIN COUNTER BOOKKEEPING\n',1)[1].split('-- END COUNTER BOOKKEEPING',1)[0]
checks=r'''
local target,other,body,torso={},{},{},{}
observeAttack(target,'FollowPath')
assert(not reserveCounter(target,torso,body),'movement cannot queue a counter')
observeAttack(target,'Swing')
local cancelled=assert(reserveCounter(target,torso,body))
assert(not reserveCounter(target,torso,body),'same pending attack cannot be queued twice')
-- Regression: dispatch validation found target outside range; nothing was sent.
releaseCounter(cancelled)
local retry=assert(reserveCounter(target,torso,body),'unsent counter must be retryable in same swing')
releaseCounter(retry)
-- A failed FireServer call also must not consume the attack.
local failed=assert(reserveCounter(target,torso,body))
local ok=pcall(function() error('synthetic send failure') end)
if ok then commitCounter(failed) end
releaseCounter(failed)
local sent=assert(reserveCounter(target,torso,body))
commitCounter(sent);releaseCounter(sent)
assert(not reserveCounter(target,torso,body),'successfully sent counter is consumed')
observeAttack(target,'FollowPath');observeAttack(target,'Swing')
local stale=assert(reserveCounter(target,torso,body))
observeAttack(target,'FollowPath');observeAttack(target,'Swing')
assert(not counterCurrent(stale),'request for prior attack cannot hit new swing')
local current=assert(reserveCounter(target,torso,body))
releaseCounter(stale)
assert(pendingCounters[target]==current,'stale callback cannot clear new reservation')
commitCounter(stale)
assert(not countered[target],'stale callback cannot consume new attack')
observeAttack(other,'Swing')
local simultaneous=assert(reserveCounter(other,torso,body))
commitCounter(current);releaseCounter(current)
assert(counterCurrent(simultaneous) and pendingCounters[other]==simultaneous,'targets remain independent')
commitCounter(simultaneous);releaseCounter(simultaneous)
assert(not reserveCounter(other,torso,body))
print('PASS: unsent retries, send failure, duplicate prevention, stale swings and concurrent targets')
'''
with tempfile.TemporaryDirectory(prefix='gb-parry-retry-') as directory:
    runner=Path(directory)/'retry.luau'
    runner.write_text(book+checks)
    subprocess.run(['luau',str(runner)],check=True)
