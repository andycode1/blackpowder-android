"""Use a fake transport: no real webhook or external messages."""
from pathlib import Path
import subprocess
import tempfile
root=Path(__file__).resolve().parent.parent
setup=r'''
local now=10000
local os={time=function() return now end,date=function() return '2026-12-22T00:00:00Z' end}
local env={GBWebhook='https://discord.com/api/webhooks/123/fake-test-token',GBWebhookInterval=60}
local function getgenv() return env end
local wallet={Value=100}
local player={FindFirstChild=function() return {FindFirstChild=function() return wallet end} end}
local http={JSONEncode=function(_,p) return p end,JSONDecode=function(_,p) return p end}
local game={GetService=function(_,name) return name=='Players' and {LocalPlayer=player} or http end}
game.Players={LocalPlayer=player}
local workspace={GetAttribute=function() return 'Hougoumont' end}
local task={spawn=function(fn) fn() end}
local sent={};local response={StatusCode=204}
local function request(p) sent[#sent+1]=p;return response end
local runner={wave=12,status='Running',deaths=2,hops=3}
local create=(function()
'''
checks=r'''
end)()
local s=create(runner,{})
s.tick();assert(#sent==1 and s.sent==1,'opt-in sends initial report')
assert(sent[1].Body.allowed_mentions.parse and #sent[1].Body.embeds[1].fields==8,'formatted embed and no mentions')
wallet.Value=125;now+=15;s.tick();assert(s.data.earned==25 and #sent==1,'sample without spamming webhook')
wallet.Value=110;now+=15;s.tick();assert(s.data.earned==25,'spending does not subtract earned Francs')
wallet.Value=130;now+=3600;s.tick();assert(s.data.earned==45 and #s.data.buckets==2,'hour bins track actual wallet increases')
local carry=s.carry();s.destroy();local replacement=create(runner,carry)
replacement.sample(now);assert(replacement.data.earned==45,'reload/hop carry does not count the balance again')
response={StatusCode=429,Body={retry_after=120}};replacement.tick();local before=#sent
now+=60;replacement.tick();assert(#sent==before,'rate limit defers sends')
now+=61;response={StatusCode=404};replacement.tick();before=#sent
now+=7200;replacement.tick();assert(#sent==before,'deleted webhook is disabled instead of retried')
env.GBWebhook='';local disabled=create(runner,{});disabled.tick();assert(#sent==before,'blank URL sends nothing')
env.GBWebhook='https://example.com/anything';disabled=create(runner,{});disabled.tick();assert(#sent==before,'only explicit Discord webhook URLs are accepted')
for i=1,40 do now+=3600;wallet.Value+=1;replacement.sample(now) end
assert(#replacement.data.buckets<=24,'chart storage is bounded for long sessions')
print('Webhook embed, wallet accounting, hourly bins, carry, rate limits, invalid URLs and bounded storage passed (fake transport)')
'''
with tempfile.TemporaryDirectory(prefix='gb-webhook-') as directory:
    path=Path(directory)/'test.luau';path.write_text(setup+(root/'webhook_runtime.luau').read_text()+checks)
    subprocess.run(['luau',str(path)],check=True)
