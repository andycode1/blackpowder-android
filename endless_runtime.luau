return function(parts,carry)
    local env=(type(getgenv)=='function' and getgenv()) or _G
    local previous=env.GBEndlessRunner
    if not carry and previous and previous.jobId==game.JobId then
        carry={config=previous.config,visited=previous.visited,history=previous.history,hops=previous.hops,
            deaths=previous.deaths,deathHistory=previous.deathHistory,departureCommitted=previous.departureCommitted,departureCommitReason=previous.departureCommitReason,jobId=game.JobId,rewardProgress=previous.rewardProgress,telemetry=previous.telemetry and previous.telemetry.carry(),mobileLowMode=previous.mobileLowMode}
    end
    if previous and previous.destroy then previous.destroy() end
    carry=carry or {}
    local Players=game:GetService('Players')
    local RS=game:GetService('RunService')
    local Rep=game:GetService('ReplicatedStorage')
    local HTTP=game:GetService('HttpService')
    local Teleport=game:GetService('TeleportService')
    local player=Players.LocalPlayer
    local Policy=assert(loadstring(parts.policy))()
    local cfg={hopWave=25,targetWave=20,maxTargetWave=20,minPlayers=10,populationGrace=45,visitCooldown=900,
        preferredRegion='US West',preferredMap='',refreshSeconds=45,autoJoin=true,autoEquip=true,preferredClass='Sapper',dryRun=false,hoppingEnabled=true,buildingEnabled=true,allowSoloBuilding=true,teamCareEnabled=true,manageIdle=true}
    for k,v in pairs(carry.config or env.GBEndlessConfig or {}) do if cfg[k]~=nil then cfg[k]=v end end
    local function setting(k,default,low,high)
        local v=tonumber(cfg[k]);if not v or v~=v or math.abs(v)==math.huge then v=default end
        cfg[k]=math.clamp(v,low,high)
    end
    setting('hopWave',25,3,100);setting('targetWave',20,0,cfg.hopWave-1)
    setting('maxTargetWave',20,0,cfg.hopWave-1);setting('refreshSeconds',45,20,180)
    setting('minPlayers',10,1,19);setting('populationGrace',45,10,180);setting('visitCooldown',900,60,7200)
    local state={config=cfg,status='loading',hops=carry.hops or 0,visited=carry.visited or {},history=carry.history or {},errors={},stopped=false,deaths=carry.deaths or 0,pendingSapper=true}
    state.jobId=game.JobId
    state.deathHistory=carry.deathHistory or {}
    state.departureCommitted=carry.jobId==game.JobId and carry.departureCommitted or false
    state.departureCommitReason=state.departureCommitted and carry.departureCommitReason or nil
    state.rewardProgress=carry.jobId==game.JobId and carry.rewardProgress or {}
    state.rewardProgress=state.rewardProgress or {}
    env.GBEndlessRunner=state
    local token=carry.token or HTTP:GenerateGUID(false)
    local tokenFile='GBEndlessRunner.active'
    local persistentToken=type(writefile)=='function' and type(readfile)=='function'
    if persistentToken then local ok=pcall(writefile,tokenFile,token);persistentToken=ok end
    local connections={}
    local lifeConnections={}
    local ownedLoader,ownedMotion,ownedBuilder,ownedCare
    local lastRows,lastRowsAt={},0
    local lastRequest,lastJoin,lastEquip=-math.huge,-math.huge,-math.huge
    local lastClassRequest,lastActivityResume=-math.huge,-math.huge
    local cycleRequested=false
    state.requestLog={}
    local function logRequest(kind,class)
        state.requestLog[#state.requestLog+1]={time=os.clock(),kind=kind,class=class,jobId=game.JobId}
        if #state.requestLog>10 then table.remove(state.requestLog,1) end
    end
    local hopPending,hopStarted=false,0
    local resumeQueued=false
    local refreshPending=false
    local function errorAt(k,err) state.errors[k]=tostring(err) end
    local function active() return not state.stopped and env.GBEndlessRunner==state end
    local ownedMobile
    local mobileEnabled=env.GBMobileLowMode
    if mobileEnabled==nil then mobileEnabled=carry.mobileLowMode end
    state.mobileLowMode=mobileEnabled~=false
    local function setupOptionalRuntime()
        if parts.mobile and not ownedMobile then
            local ok,part=pcall(function() return assert(loadstring(parts.mobile))()({enabled=state.mobileLowMode}) end)
            if ok then ownedMobile=part;state.performance=part else errorAt('mobile','Mobile optimization unavailable') end
        end
        if parts.webhook and not state.telemetry then
            local ok,part=pcall(function() return assert(loadstring(parts.webhook))()(state,carry.telemetry or {}) end)
            if ok then state.telemetry=part else errorAt('telemetry','Reporting unavailable') end
        end
    end
    local pausedIdle={}
    local function manageIdle(enabled)
        if not enabled then
            for connection in pairs(pausedIdle) do pcall(function() connection:Enable() end) end
            pausedIdle={};state.idleSuppressed=0;return
        end
        -- Arceus X documented API path: getconnections + gettenv, with
        -- getscriptenvs/getsenv to resolve the game's AntiAFK module env.
        -- No getfenv: it is absent from the Arceus X API surface.
        if type(getconnections)~='function' then state.idleStatus='Executor cannot manage game idle callbacks';return end
        local client=Rep:FindFirstChild('Client');local modules=client and client:FindFirstChild('Modules')
        local module=modules and modules:FindFirstChild('AntiAFK')
        if not module then return end
        local moduleEnv
        if type(getscriptenvs)=='function' then
            local ok,map=pcall(getscriptenvs)
            if ok and type(map)=='table' then moduleEnv=map[module] end
        end
        if not moduleEnv and type(getsenv)=='function' then
            local ok,env=pcall(getsenv,module)
            if ok and type(env)=='table' then moduleEnv=env end
        end
        if not moduleEnv or type(gettenv)~='function' then state.idleStatus='Executor cannot inspect game idle callback environments';return end
        for _,signal in ipairs({RS.Heartbeat,player.Idled}) do
            local listed,connections=pcall(getconnections,signal)
            if listed and type(connections)=='table' then
                for _,connection in ipairs(connections) do
                    if connection.Enabled==true and connection.Thread then
                        local ok,env=pcall(gettenv,connection.Thread)
                        if ok and env==moduleEnv then
                            local disabled=pcall(function() connection:Disable() end)
                            if disabled then pausedIdle[connection]=true end
                        end
                    end
                end
            end
        end
        local count=0;for _ in pairs(pausedIdle) do count+=1 end
        state.idleSuppressed=count;state.idleStatus='Game idle callbacks paused while runner is active'
    end
    local function listen(signal,fn) local c=signal:Connect(fn);connections[#connections+1]=c;return c end
    local function releasePath() if ownedMotion and ownedMotion.resetRoute then ownedMotion.resetRoute() end end
    function state.destroy()
        if state.stopped then return end
        state.stopped=true;state.status='stopped';releasePath()
        manageIdle(false)
        for _,c in ipairs(connections) do c:Disconnect() end
        for _,c in ipairs(lifeConnections) do c:Disconnect() end
        if ownedCare and env.GBTeamCare==ownedCare then ownedCare.destroy() end
        if ownedBuilder and env.GBBuilder==ownedBuilder then ownedBuilder.destroy() end
        if ownedMotion and env.GBEndlessNavigation==ownedMotion then ownedMotion.destroy() end
        if ownedLoader and env.SapperLoader==ownedLoader then ownedLoader.destroy() end
        if state.telemetry then state.telemetry.destroy() end
        if ownedMobile then ownedMobile.destroy() end
        local c=player.Character;local h=c and c:FindFirstChildOfClass('Humanoid');if h then h:Move(Vector3.zero,false) end
        if persistentToken then
            local ok,current=pcall(readfile,tokenFile)
            if ok and current==token then pcall(writefile,tokenFile,'stopped:'..token) end
        end
        if env.GBEndlessRunner==state then env.GBEndlessRunner=nil end
    end
    local function bootstrap()
        local resume={parts=parts,carry={config=cfg,visited=state.visited,history=state.history,hops=state.hops+1,deaths=state.deaths,deathHistory=state.deathHistory,departureCommitted=state.departureCommitted,departureCommitReason=state.departureCommitReason,token=token,jobId=game.JobId,rewardProgress=state.rewardProgress}}
        resume.carry.telemetry=state.telemetry and state.telemetry.carry()
        resume.carry.mobileLowMode=state.mobileLowMode
        local data=HTTP:JSONEncode(resume)
        local check=persistentToken and ('local ok,t=pcall(readfile,'..string.format('%q',tokenFile)..');if not ok or t~='..string.format('%q',token)..' then return end;') or ''
        return 'task.spawn(function() '..check..' if not game:IsLoaded() then game.Loaded:Wait() end; local e=(type(getgenv)=="function" and getgenv()) or _G;if e.GBEndlessRunner then return end;local p=game:GetService("HttpService"):JSONDecode('..string.format('%q',data)..');assert(loadstring(p.parts.runtime))()(p.parts,p.carry) end)'
    end
    local function queueResume()
        if resumeQueued then return true end
        local queue=queue_on_teleport
        if type(queue)~='function' then return false,'queue_on_teleport unavailable; continuous hopping requires executor support' end
        local ok,result=pcall(function() queue(bootstrap()) end)
        if ok then resumeQueued=true end
        return ok,result
    end
    state.buildResumeScript=bootstrap
    local function refresh()
        if refreshPending or not active() then return end
        refreshPending=true;lastRequest=os.clock()
        Rep.ServerBrowserEvent:FireServer('Refresh')
        task.delay(15,function() if active() then refreshPending=false end end)
    end
    local function readRound()
        local states=Rep:FindFirstChild('GameStates')
        local play=states and states:FindFirstChild('Gameplay')
        local round=play and play:FindFirstChild('RoundNumber')
        return round and round.Value
    end
    local function tryHop()
        if hopPending or not active() then return end
        if os.clock()-lastRowsAt>90 then state.status='refreshing server browser';if os.clock()-lastRequest>cfg.refreshSeconds then refresh() end;return end
        local selected,count=Policy.select(lastRows,cfg,game.JobId,state.visited,os.time(),Rep:GetAttribute('Version'))
        state.candidateCount=count;state.destination=selected and {id=selected.JobId,wave=selected.Wave,map=selected.Map,players=selected.Players}
        if not selected then state.status='no eligible Endless server; waiting for refresh';return end
        if cfg.dryRun then state.status='dry-run destination ready';return end
        local previousVisit=state.visited[selected.JobId]
        state.visited[selected.JobId]=os.time()
        state.history[#state.history+1]={from=game.JobId,mode=state.mode,wave=state.wave,to=selected.JobId,listedWave=selected.Wave,time=os.time()}
        if #state.history>8 then table.remove(state.history,1) end
        local ok,err=queueResume()
        if not ok then table.remove(state.history);state.visited[selected.JobId]=previousVisit;state.status='cannot queue restart';errorAt('queue',err);return end
        hopPending=true;hopStarted=os.clock();state.status='joining Endless wave '..tostring(selected.Wave)
        state.teleportPending=true
        state.hopRequests=(state.hopRequests or 0)+1
        task.spawn(function()
            local success,result=pcall(function() return Rep.ServerBrowserFunc:InvokeServer('Join',{Type='Normal',ID=selected.JobId},false,false) end)
            if active() and (not success or result==false) then hopPending=false;state.teleportPending=false;lastRowsAt=0;errorAt('teleport',result) end
        end)
    end
    function state.requestHop()
        if active() and cfg.hoppingEnabled then state.manualHopRequested=true end
    end
    local function setupComponents()
        if ownedLoader then return end
        local ok,err=pcall(function() assert(loadstring(parts.loader))() end)
        if not ok then errorAt('loader',err);return end
        ownedLoader=env.SapperLoader
        if not ownedLoader or not ownedLoader.ready then errorAt('loader','Sapper loader reported component errors') end
        if env.GBGroupStrafe and env.GBGroupStrafe.destroy then env.GBGroupStrafe.destroy() end
        local good,why=pcall(function() assert(loadstring(parts.motion))() end)
        if good then
            ownedMotion=env.GBEndlessNavigation
            if ownedMotion then ownedMotion.endlessRunner=true end
            if ownedMotion then ownedMotion.activePredicate=function() return active() and not cfg.dryRun and not hopPending and workspace:GetAttribute('Gamemode')=='Endless' and Policy.allowedMap(workspace:GetAttribute('Map')) end end
        else errorAt('motion',why) end
        if parts.builder then
            local built,why=pcall(function() assert(loadstring(parts.builder))() end)
            if built then
                ownedBuilder=env.GBBuilder
                if ownedBuilder then ownedBuilder.extendAlliedLines=true;ownedBuilder.snapPlacementTurn=true;ownedBuilder.requireTeamCover=not cfg.allowSoloBuilding;ownedBuilder.activePredicate=function() return active() and cfg.buildingEnabled and not cfg.dryRun and not hopPending and workspace:GetAttribute('Gamemode')=='Endless' and Policy.allowedMap(workspace:GetAttribute('Map')) end end
            else errorAt('builder',why) end
        end
        if parts.care then
            local good,why=pcall(function() assert(loadstring(parts.care))() end)
            if good then
                ownedCare=env.GBTeamCare
                if ownedCare then ownedCare.activePredicate=function() return active() and cfg.teamCareEnabled and not cfg.dryRun and not hopPending and workspace:GetAttribute('Gamemode')=='Endless' and Policy.allowedMap(workspace:GetAttribute('Map')) end end
            else errorAt('team care',why) end
        end
        if env.GBKillAura then
            env.GBKillAura.autoFace=false;env.GBKillAura.frontOnly=true
            env.GBKillAura.endlessFacing=function()
                return active() and not cfg.dryRun and not hopPending and not state.departureCommitted
                    and workspace:GetAttribute('Gamemode')=='Endless' and Policy.allowedMap(workspace:GetAttribute('Map'))
                    and not (ownedMotion and ownedMotion.bomberEscape)
                    and not (ownedBuilder and (ownedBuilder.running or ownedBuilder.preparing))
            end
            env.GBKillAura.anticipateRunners=true;env.GBKillAura.preparationRange=30
            if ownedMobile and ownedMobile.active then env.GBKillAura.animations=false end
        end
        if ownedMobile and ownedMobile.active then
            if env.GBAutoRepair then env.GBAutoRepair.animations=false end
            if env.GBAutoShove then env.GBAutoShove.animations=false end
        end
        local sampleElapsed=0
        listen(RS.Heartbeat,function(dt)
            local low=ownedMobile and ownedMobile.active
            sampleElapsed+=dt;if sampleElapsed<(low and 1 or 0.2) then return end;sampleElapsed=0
            if not active() then return end
            local c=player.Character;local h=c and c:FindFirstChildOfClass('Humanoid');local root=c and c:FindFirstChild('HumanoidRootPart')
            if not h or h.Health<=0 or not root then return end
            local n=ownedMotion;local b=ownedBuilder;local a=env.GBKillAura
            local v=root.AssemblyLinearVelocity;local position=root.Position
            local sample={time=os.clock(),health=h.Health,position={x=position.X,y=position.Y,z=position.Z},
                speed=math.sqrt(v.X*v.X+v.Z*v.Z),navigation=n and n.status,nearby=n and n.nearby,
                nearest=n and type(n.nearest)=='number' and n.nearest<math.huge and n.nearest or nil,focus=n and n.focusType,input=n and n.inputThrottle,
                tool=c:FindFirstChildOfClass('Tool') and c:FindFirstChildOfClass('Tool').Name,
                afk=player:GetAttribute('AFKDetected')==true,beenHit=c:GetAttribute('BeenHit')==true,
                building=b and b.status,working=b and b.running,attacking=a and a.status,threats=n and table.clone(n.threatTypes or {})}
            state.lifeSamples=state.lifeSamples or {};state.lifeSamples[#state.lifeSamples+1]=sample
            if #state.lifeSamples>(low and 4 or 20) then table.remove(state.lifeSamples,1) end
        end)
    end
    local function joinAndEquip()
        local c=player.Character;local h=c and c:FindFirstChildOfClass('Humanoid')
        local actualClass=c and c:GetAttribute('CurrentClass')
        state.actualClass=actualClass
        if actualClass=='Sapper' and h and h.Health>0 then state.pendingSapper=false;state.spawnState='Alive as Sapper' end
        if h and h.Health>0 then
            cycleRequested=true
            state.pendingSapper=false
        end
        if cfg.autoJoin and not (cfg.hoppingEnabled and state.departureCommitted)
            and (not c or (h and h.Health<=0)) and not cycleRequested
            and os.clock()-lastJoin>20 and not cfg.dryRun then
            local remotes=Rep:FindFirstChild('Remotes')
            local join=remotes and remotes:FindFirstChild('JoinMatch')
            local events=Rep:FindFirstChild('Events');local regiment=events and events:FindFirstChild('Regiment')
            local change=regiment and regiment:FindFirstChild('ChangeClass')
            if join and (cfg.preferredClass~='Sapper' or change) then
                -- Claim the cycle before firing; CharacterAdded must not reopen it.
                cycleRequested=true
                lastJoin=os.clock()
                state.pendingSapper=cfg.preferredClass=='Sapper'
                join:FireServer()
                state.spawnRequests=(state.spawnRequests or 0)+1
                logRequest('JoinMatch',cfg.preferredClass)
                if cfg.preferredClass=='Sapper' then
                    change:FireServer('Sapper',player:GetAttribute('Regiment') or 1,player:GetAttribute('Country') or 'French','Infantry')
                    lastClassRequest=os.clock()
                    state.classRequests=(state.classRequests or 0)+1
                    logRequest('ChangeClass','Sapper')
                    state.spawnState='Sapper requested; waiting for server spawn'
                end
            end
        end
        if cfg.autoEquip and not (ownedCare and ownedCare.shouldHold()) and not (ownedBuilder and (ownedBuilder.running or ownedBuilder.preparing or (ownedBuilder.keepingHammer and ownedBuilder.readyToHoldHammer()))) and h and h.Health>0 and os.clock()-lastEquip>2 and not cfg.dryRun then
            local values=c:FindFirstChild('UserStates');local grabbed=values and values:FindFirstChild('Grabbed');local pin=values and values:FindFirstChild('Pin')
            if grabbed and grabbed.Value>0 or pin and pin.Value~='None' then return end
            lastEquip=os.clock()
            local current=c:FindFirstChildOfClass('Tool')
            if current and current:FindFirstChild('Configuration') and current.Configuration:GetAttribute('Damage') then return end
            local backpack=player:FindFirstChildOfClass('Backpack')
            for _,tool in ipairs(backpack and backpack:GetChildren() or {}) do
                local config=tool:FindFirstChild('Configuration')
                if tool:IsA('Tool') and config and type(config:GetAttribute('Damage'))=='number' and config:GetAttribute('LimitRange') then h:EquipTool(tool);break end
            end
        end
    end
    local function bindLife(character)
        for _,c in ipairs(lifeConnections) do c:Disconnect() end
        table.clear(lifeConnections)
        local initialHuman=character:FindFirstChildOfClass('Humanoid')
        if not initialHuman or initialHuman.Health>0 then cycleRequested=true end
        state.pendingSapper=false
        state.lifeSamples={}
        local lifeStarted=os.clock()
        local deathHandled=false
        releasePath()
        task.spawn(function()
            local h=character:FindFirstChildOfClass('Humanoid') or character:WaitForChild('Humanoid',10)
            if not h or not active() or player.Character~=character then return end
            lifeConnections[#lifeConnections+1]=h.Died:Connect(function()
                if deathHandled or not active() or player.Character~=character then return end
                deathHandled=true
                local n=ownedMotion;local b=ownedBuilder;local a=env.GBKillAura
                local root=character:FindFirstChild('HumanoidRootPart');local position=root and root.Position
                local entry={time=os.time(),jobId=game.JobId,map=workspace:GetAttribute('Map'),wave=readRound(),health=h.Health,
                    position=position and {x=position.X,y=position.Y,z=position.Z},navigation=n and n.status,
                    nearby=n and n.nearby,focus=n and n.focusType,building=b and b.status,
                    working=b and b.running,attacking=a and a.status,damage={},samples=table.clone(state.lifeSamples or {})}
                local history=n and n.damageHistory or {}
                for i=math.max(1,#history-3),#history do
                    local damage=history[i]
                    if damage.time and damage.time>=lifeStarted then
                        entry.damage[#entry.damage+1]={before=damage.before,after=damage.after,status=damage.status,
                            nearby=damage.nearby,focus=damage.focus,building=damage.building,attacking=damage.attacking,lastReject=damage.lastReject}
                    end
                end
                state.deathHistory[#state.deathHistory+1]=entry
                if #state.deathHistory>8 then table.remove(state.deathHistory,1) end
                state.deaths=state.deaths+1;state.pendingSapper=true
                state.spawnState='dead; Sapper selection will be requested again'
                cycleRequested=false;releasePath()
            end)
        end)
    end
    task.spawn(function()
        if not game:IsLoaded() then game.Loaded:Wait() end
        -- Auto-execute safety: only touch mobile settings or game APIs once
        -- this is actually Blackpowder. Unrelated games exit with no changes.
        local browser=Rep:WaitForChild('ServerBrowserEvent',15)
        if not browser then state.destroy();state.status='not Blackpowder; stopped';return end
        if not active() then return end
        setupOptionalRuntime()
        listen(player.CharacterAdded,bindLife)
        listen(player.OnTeleport,function(teleportState)
            if teleportState==Enum.TeleportState.Started and active() then
                local ok,err=queueResume()
                if not ok then errorAt('queue',err) end
            end
        end)
        if player.Character then bindLife(player.Character) end
        listen(browser.OnClientEvent,function(kind,data)
            if kind=='ReturnListing' and type(data)=='table' then lastRows=data;lastRowsAt=os.clock();refreshPending=false;state.listedServers=#data end
            if kind=='TeleFailCallback' then hopPending=false;resumeQueued=false;state.teleportPending=false;lastRowsAt=0;errorAt('teleport','server rejected join') end
        end)
        listen(Teleport.TeleportInitFailed,function(who,result,message)
            if who==player then hopPending=false;resumeQueued=false;state.teleportPending=false;lastRowsAt=0;errorAt('teleport',tostring(result)..': '..tostring(message)) end
        end)
        state.visited[game.JobId]=os.time()
        if cfg.hoppingEnabled then refresh() end
        while active() do
            local ok,err=pcall(function()
                local mode=workspace:GetAttribute('Gamemode');local map=workspace:GetAttribute('Map');local wave=readRound()
                state.mode=mode;state.wave=wave
                if state.telemetry then state.telemetry.tick() end
                local rewardCharacter=player.Character
                local rewardHuman=rewardCharacter and rewardCharacter:FindFirstChildOfClass('Humanoid')
                local stats=player:FindFirstChild('leaderstats')
                local francs=stats and stats:FindFirstChild('Francs')
                local lifeId
                if rewardCharacter then
                    local ok,id=pcall(function() return rewardCharacter:GetDebugId() end)
                    lifeId=ok and id or (tostring(rewardCharacter)..':'..tostring(state.deaths))
                end
                local plannedHop=state.departureCommitted or state.manualHopRequested
                -- Preserve an eligible dead life's departure before a new
                -- character resets the payout state in observeRewards.
                if cfg.hoppingEnabled and plannedHop then
                    local ready,reason=Policy.rewardDeparture(state.rewardProgress,true,os.clock())
                    if ready then state.departureCommitted=true;state.departureCommitReason=reason end
                end
                Policy.observeRewards(state.rewardProgress,wave,
                    francs and francs.Value,rewardHuman~=nil and rewardHuman.Health>0,os.clock(),lifeId)
                local members=Players:GetPlayers();local living=0
                for _,mate in members do
                    local mc=mate~=player and mate.Character;local mh=mc and mc:FindFirstChildOfClass('Humanoid')
                    if mh and mh.Health>0 and (player.Neutral or mate.Team==player.Team) then living+=1 end
                end
                state.livingTeammates=living
                local rewardReady,rewardReason=Policy.rewardDeparture(state.rewardProgress,plannedHop,os.clock())
                if cfg.hoppingEnabled and plannedHop and rewardReady then state.departureCommitted=true;state.departureCommitReason=rewardReason end
                if state.departureCommitted then rewardReady=true;rewardReason=state.departureCommitReason end
                state.rewardStatus=rewardReason

                state.playerCount=#members
                local populationReady
                state.lowPopulationSince,populationReady=Policy.populationStatus(state.playerCount,cfg.minPlayers,state.lowPopulationSince,os.clock(),cfg.populationGrace)
                for id,time in pairs(state.visited) do if os.time()-time>cfg.visitCooldown*2 then state.visited[id]=nil end end
                if hopPending and os.clock()-hopStarted>45 then hopPending=false;state.teleportPending=false;lastRowsAt=0;errorAt('teleport','join timed out') end
                if cfg.hoppingEnabled and os.clock()-lastRequest>cfg.refreshSeconds then refresh() end
                manageIdle(cfg.manageIdle and not cfg.dryRun and mode=='Endless' and Policy.allowedMap(map))
                if cfg.hoppingEnabled and mode and Policy.needsHop(mode,nil,cfg.hopWave,map) then state.departureReason='Unsupported map or mode';tryHop()
                elseif mode=='Endless' and Policy.allowedMap(map) then
                    state.status=cfg.dryRun and 'dry-run Endless monitor' or 'running Endless'
                    if not cfg.dryRun and player:GetAttribute('AssetsLoaded') then
                        if player:GetAttribute('AFKDetected') and os.clock()-lastActivityResume>15 then
                            local remotes=Rep:FindFirstChild('Remotes')
                            local resume=remotes and remotes:FindFirstChild('OnAFKSignalReceived')
                            if resume then
                                -- Same resume message as the game's normal InputBegan handler.
                                resume:FireServer(true);lastActivityResume=os.clock()
                                state.activityResumes=(state.activityResumes or 0)+1
                            end
                        end
                        setupComponents();joinAndEquip()
                        state.motionStatus=ownedMotion and ownedMotion.status
                        if cfg.buildingEnabled and ownedBuilder and not (ownedCare and (ownedCare.isReceivingHeal() or ownedCare.shouldHold())) then
                            ownedBuilder.consider({allowSolo=cfg.allowSoloBuilding,atTeamAnchor=ownedMotion and (ownedMotion.atTeamAnchor or ownedMotion.status=='holding with team')})
                            state.buildingStatus=ownedBuilder.status
                        end
                        state.teamCareStatus=ownedCare and ownedCare.status
                        local c=player.Character;local h=c and c:FindFirstChildOfClass('Humanoid')
                        if not h or h.Health<=0 then state.status='waiting for allowed spawn window' end
                    end
                    if cfg.hoppingEnabled and populationReady then state.departureReason='Sustained low population';tryHop()
                    elseif cfg.hoppingEnabled and plannedHop then
                        if rewardReady then state.departureReason=rewardReason;tryHop()
                        else state.status=rewardReason end
                    end
                else state.status='waiting for game mode' end
            end)
            if not ok then errorAt('loop',err) end
            task.wait(1)
        end
    end)
    return state
end
