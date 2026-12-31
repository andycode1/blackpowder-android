local Policy={}
local function finite(v) return type(v)=='number' and v==v and math.abs(v)<math.huge end
local mapPriorities={tyroleanvillage=1,hougoumont=2,lahayesainte=3,irrenanstaltschwarzbach=4}
local function mapPriority(map)
    if type(map)~='string' then return nil end
    return mapPriorities[map:lower():gsub('[^%a]','')]
end
function Policy.allowedMap(map)
    return mapPriority(map)~=nil
end
function Policy.skipMap(map) return not Policy.allowedMap(map) end
function Policy.needsHop(mode,wave,threshold,map)
    return (map~=nil and Policy.skipMap(map)) or mode~='Endless' or (finite(wave) and wave>=threshold)
end
-- Payouts follow server wave milestones. The wallet confirms the boundary.
function Policy.observeRewards(progress,wave,francs,alive,now,lifeId)
    local newLife=alive and ((lifeId and progress.lifeId and lifeId~=progress.lifeId)
        or (progress.alive==false and progress.wasAlive))
    if newLife then
        progress.targetWave=nil
        progress.paidWave=nil
        progress.payoutAt=nil
    end
    if newLife or not alive then progress.eligibleWave=nil end
    if alive and not newLife and progress.alive and finite(wave)
        and wave>=5 and wave%5==0 and progress.wave==wave-1 then
        progress.eligibleWave=wave
    end
    if lifeId then progress.lifeId=lifeId end
    local milestone=progress.eligibleWave
    if alive and milestone and finite(wave) and wave>=milestone and wave<=milestone+1
        and finite(francs) and finite(progress.francs) and francs>progress.francs
        and progress.paidWave~=milestone then
        progress.paidWave=milestone
        progress.payoutAt=now
    end
    if finite(francs) then progress.francs=francs end
    progress.wave=wave
    progress.alive=alive
    progress.wasAlive=progress.wasAlive or alive
    return progress
end

function Policy.rewardDeparture(progress,requested,now)
    if not requested then return false,'Normal play' end
    if not progress.alive then
        if progress.wasAlive then return true,'Life ended; restart on a lower wave' end
        return false,'Waiting for first spawn'
    end
    local wave=progress.wave
    if not finite(wave) then return false,'Waiting for server wave' end
    if not progress.targetWave then
        -- The wallet update for entering wave 5 can arrive late.
        progress.targetWave=math.max(5,math.ceil((wave-1)/5)*5)
    end
    local target=progress.targetWave
    if progress.paidWave and progress.paidWave>=target then
        if now-progress.payoutAt<2 then return false,'Confirming francs before departure' end
        return true,'Server milestone payout observed'
    end
    if wave<target then return false,'Waiting for server wave '..target end
    if wave>target+1 then return true,'Payout window passed without a confirmed credit' end
    return false,'Waiting for francs to replicate'
end
function Policy.populationStatus(count,minimum,since,now,grace)
    if not finite(count) or not finite(minimum) or count>=minimum then return nil,false end
    since=since or now
    return since,now-since>=grace
end
function Policy.lateDeparture(progress,wave,livingTeammates,healthRatio)
    if not finite(wave) or wave<22 then return false end
    if not progress.alive then return progress.wasAlive==true,'Late-wave life ended' end
    if finite(livingTeammates) and livingTeammates<8 then return true,'Late waves with fewer than eight living teammates' end
    if finite(healthRatio) and healthRatio<=.55 then return true,'Late waves with low health' end
    return false
end
function Policy.select(rows,settings,current,visited,now,version)
    local ranked={}
    for _,row in ipairs(rows) do
        local wave,count=row.Wave,row.Players
        local id=row.JobId
        if type(id)=='string' and #id>0 and id~=current and row.Gamemode=='Endless'
            and not Policy.skipMap(row.Map)
            and row.Platform=='PC/Console' and not row.CustomInfo and not row.IsPrivate
            and not row.VCOnly and not row.Hardcore and (not version or row.Version==version)
            and finite(wave) and wave>=0 and wave<=settings.maxTargetWave and wave<settings.hopWave
            and finite(count) and count>=settings.minPlayers and count<20
            and (not visited[id] or now-visited[id]>settings.visitCooldown) then
            ranked[#ranked+1]=row
        end
    end
    table.sort(ranked,function(a,b)
        local am,bm=mapPriority(a.Map),mapPriority(b.Map)
        if am~=bm then return am<bm end
        if a.Wave~=b.Wave then return a.Wave<b.Wave end
        local ar,br=a.Players<19,b.Players<19
        if ar~=br then return ar end
        local ap,bp=a.Region==settings.preferredRegion,b.Region==settings.preferredRegion
        if ap~=bp then return ap end
        if a.Players~=b.Players then return a.Players>b.Players end
        return a.JobId<b.JobId
    end)
    return ranked[1],#ranked
end
return Policy
