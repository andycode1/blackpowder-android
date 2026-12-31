local P=require('../endless_policy')
local cfg={hopWave=25,targetWave=20,maxTargetWave=20,minPlayers=1,visitCooldown=900,preferredRegion='US West'}
local function server(id,wave,overrides)
    local v={JobId=id,Wave=wave,Players=10,Map='Hougoumont',Gamemode='Endless',Platform='PC/Console',Version='v1'}
    for k,x in pairs(overrides or {}) do v[k]=x end
    return v
end
assert(P.needsHop('Objective',0,25) and P.needsHop('Endless',25,25))
assert(not P.needsHop('Endless',24,25) and not P.needsHop('Endless',nil,25))
local rows={server('current',20),server('full',20,{Players=20}),server('too-high',25),server('objective',20,{Gamemode='Objective'}),server('mobile',20,{Platform='Mobile'}),server('private',20,{IsPrivate=true}),server('custom',20,{CustomInfo={}}),server('vc',20,{VCOnly=true}),server('old',20,{Version='old'}),server('unknown','20'),server('visited',20),server('good',19)}
local selected,count=P.select(rows,cfg,'current',{visited=990},1000,'v1')
assert(selected.JobId=='good' and count==1,'invalid destinations must be rejected')
selected=P.select({server('near',20),server('lower',18,{Players=12})},cfg,'current',{},1000,'v1')
assert(selected.JobId=='lower','prefer lower waves')
selected=P.select({server('one-slot',20,{Players=19}),server('room',20,{Players=12})},cfg,'current',{},1000,'v1')
assert(selected.JobId=='room','prefer a spare slot')
assert(P.select({},cfg,'current',{},1000,'v1')==nil,'no blind fallback')
assert(P.select({server('visited',20)},cfg,'current',{visited=1},1000,'v1')~=nil,'expired visit can be retried')
cfg.hopWave=22
assert(P.select({server('edge',22)},cfg,'current',{},1000,'v1')==nil,'target below configured hop wave')
print('Endless destination and threshold checks passed')

assert(P.allowedMap('Irrenanstalt Schwarzbach') and P.allowedMap('IrrenanstaltSchwarzbach'))
assert(P.skipMap("La ferme d'En-Haut") and P.skipMap('LaFermeDEnHaut'))
assert(not P.skipMap('Hougoumont') and P.skipMap(nil))
assert(not P.needsHop('Endless',2,25,'Irrenanstalt Schwarzbach'),'restored map must not trigger early departure')
assert(P.select({server('irren',0,{Map='IrrenanstaltSchwarzbach'}),server('sainte',20,{Map='La Haye Sainte'})},cfg,'current',{},1000,'v1').JobId=='sainte','La Haye Sainte retains third priority ahead of Irrenanstalt')
assert(P.select({server('irren-high',20,{Map='Irrenanstalt Schwarzbach'}),server('irren-low',2,{Map='IrrenanstaltSchwarzbach'})},cfg,'current',{},1000,'v1').JobId=='irren-low','Irrenanstalt is the fourth fallback and prefers its lowest eligible wave')

local _,eligible=P.select({server('zero',0),server('low',3),server('middle',12),server('twenty',20),server('high',21)},cfg,'current',{},1000,'v1')
assert(eligible==4,'accept every wave from zero through twenty and reject twenty-one')

selected=P.select({server('high-pop',20,{Players=18,Region='US West'}),server('low-wave',2,{Players=2})},cfg,'current',{},1000,'v1')
assert(selected.JobId=='low-wave','lower wave takes priority over population and region')

cfg.preferredMap='Hougoumont'
selected=P.select({server('houg',1,{Map='Hougoumont'}),server('tyrol',4,{Map='Tyrolean Village'})},cfg,'current',{},1000,'v1')
assert(selected.JobId=='tyrol','Tyrolean is first even with a lower-wave Hougoumont and a conflicting preference')
selected=P.select({server('sainte',0,{Map='La Haye Sainte'}),server('houg',20)},cfg,'current',{},1000,'v1')
assert(selected.JobId=='houg','Hougoumont is second, ahead of La Haye Sainte')
selected=P.select({server('sainte',0,{Map='LaHayeSainte'}),server('tyrol-high',20,{Map='Tyrolean Village'}),server('tyrol-low',3,{Map='TyroleanVillage'})},cfg,'current',{},1000,'v1')
assert(selected.JobId=='tyrol-low','lowest wave wins within the first available map, including normalized names')
assert(P.select({server('sainte',2,{Map='LaHayeSainte'})},cfg,'current',{},1000,'v1').JobId=='sainte','La Haye Sainte is the third-map fallback')
assert(P.select({server('tyrol-full',0,{Map='Tyrolean Village',Players=20}),server('houg',4)},cfg,'current',{},1000,'v1').JobId=='houg','map priority never bypasses destination eligibility')
cfg.preferredMap=''

cfg.minPlayers=10
assert(P.select({server('small',1,{Players=9}),server('enough',4,{Players=10})},cfg,'current',{},1000,'v1').JobId=='enough','population minimum beats lower wave')
local since,hop=P.populationStatus(9,10,nil,100,45);assert(since==100 and not hop)
since,hop=P.populationStatus(9,10,since,144,45);assert(not hop)
since,hop=P.populationStatus(9,10,since,145,45);assert(hop,'hop after sustained low population')
since,hop=P.populationStatus(10,10,since,146,45);assert(since==nil and not hop,'population recovery resets grace timer')

for _,name in ipairs({'Hougoumont','Tyrolean Village','La Haye Sainte','Irrenanstalt Schwarzbach'}) do
    assert(P.allowedMap(name) and not P.needsHop('Endless',1,25,name),'approved map must remain eligible')
end
for _,name in ipairs({'Vardohus Fortress','Trafalgar House',"La ferme d'En-Haut",'Unknown future map',''}) do
    assert(P.skipMap(name) and P.needsHop('Endless',1,25,name),'unapproved map must trigger departure')
    assert(P.select({server('blocked',1,{Map=name})},cfg,'current',{},1000,'v1')==nil,'unapproved destination must never be selected')
end
assert(P.select({server('missing-map',1,{Map=false})},cfg,'current',{},1000,'v1')==nil,'missing map does not bypass allowlist')
cfg.preferredMap='Vardohus Fortress'
assert(P.select({server('blocked-preference',1,{Map='Vardohus Fortress'}),server('allowed',4,{Map='Hougoumont'})},cfg,'current',{},1000,'v1').JobId=='allowed','map preference cannot override allowlist')
print('Four-map allowlist, priority order, unknown-map rejection and arrival departure checks passed')

for _,milestone in ipairs({5,10,15,25}) do
    for _,creditWave in ipairs({milestone,milestone+1}) do
        local progress={}
        P.observeRewards(progress,milestone-1,100,true,0,'late-spawn')
        assert(not P.rewardDeparture(progress,true,0) and progress.targetWave==milestone)
        P.observeRewards(progress,milestone,100,true,10,'late-spawn')
        assert(not P.rewardDeparture(progress,true,10),'wave alone does not confirm payout')
        P.observeRewards(progress,creditWave,125,true,20,'late-spawn')
        assert(not P.rewardDeparture(progress,true,21),'allow the wallet update to settle')
        assert(P.rewardDeparture(progress,true,22),'late spawn can collect the server milestone')
        assert(not P.rewardDeparture(progress,false,22),'payout alone does not request a hop')
        P.observeRewards(progress,creditWave,125,true,23,'next-life')
        assert(not P.rewardDeparture(progress,true,23),'a fresh life does not inherit payout credit')
        P.observeRewards(progress,creditWave,125,false,24)
        assert(P.rewardDeparture(progress,true,24),'death permits departure')
    end
end

local progress={}
P.observeRewards(progress,25,nil,false,0)
assert(not P.rewardDeparture(progress,true,0),'initial spawn wait does not commit departure')
P.observeRewards(progress,25,nil,true,1)
assert(not P.rewardDeparture(progress,true,1))
P.observeRewards(progress,27,nil,true,10)
assert(P.rewardDeparture(progress,true,10),'missing wallet data cannot hold departure beyond the milestone window')

local missed={}
P.observeRewards(missed,4,100,false,0)
P.observeRewards(missed,5,125,true,2,'spawned-on-five')
assert(not missed.paidWave,'spawning on the milestone is not evidence of surviving its boundary')
P.observeRewards(missed,6,150,true,3,'spawned-on-five')
assert(not missed.paidWave,'later francs cannot qualify a missed boundary')
local credited={}
P.observeRewards(credited,9,100,true,0,'just-joined')
P.observeRewards(credited,10,130,true,1,'just-joined')
assert(credited.paidWave==10 and P.rewardDeparture(credited,true,3),
    'one living wave before wave ten is enough when the wallet confirms payment')

local late={alive=true,wasAlive=true}
assert(not P.lateDeparture(late,21,4,.3))
assert(not P.lateDeparture(late,24,12,1),'healthy supported run can wait for the milestone')
assert(P.lateDeparture(late,22,7,1))
assert(P.lateDeparture(late,22,12,.55))
late.alive=false;assert(P.lateDeparture(late,22,12,1))
late.wasAlive=false;assert(not P.lateDeparture(late,22,12,1))
print('Server wave payout milestones, wallet confirmation and late-wave risk overrides passed')
