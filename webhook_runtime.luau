return function(runner,carry)
    local e=(type(getgenv)=='function' and getgenv()) or _G;local http=game:GetService('HttpService');local p=game.Players.LocalPlayer
    local url=e.GBWebhook or carry.webhook
    local interval=math.clamp(tonumber(e.GBWebhookInterval) or carry.interval or 3600,60,86400)
    local data=carry.data or {started=os.time(),earned=0,buckets={}}
    local s={status='Webhook disabled',sent=0,data=data};local busy,stopped=false,false
    local lastSend,lastSample=-math.huge,-math.huge;local failures,nextSend=0,0;local killed=false
    -- Arceus X documents request/http_request as aliases; also accept the
    -- documented http library exposed on getgenv().
    local httpLib=type(e.http)=='table' and e.http or nil
    local requestFunction=request or http_request
        or (httpLib and type(httpLib.request)=='function' and httpLib.request)
        or (type(e.request)=='function' and e.request)
        or (type(e.http_request)=='function' and e.http_request)
    local valid=type(url)=='string' and (url:match('^https://discord%.com/api/webhooks/%d+/[%w_%-]+$')
        or url:match('^https://discordapp%.com/api/webhooks/%d+/[%w_%-]+$'))
    local function finite(n) return type(n)=='number' and n==n and math.abs(n)<math.huge end
    local function readWallet()
        local stats=p:FindFirstChild('leaderstats');local francs=stats and stats:FindFirstChild('Francs')
        return francs and francs.Value
    end
    function s.sample(now)
        now=now or os.time();local wallet=readWallet()
        if finite(wallet) then
            if finite(data.wallet) then
                local increase=math.max(0,wallet-data.wallet)
                data.earned+=increase
                local hour=math.floor((now-data.started)/3600)
                local bucket=data.buckets[#data.buckets]
                if not bucket or bucket.hour~=hour then bucket={hour=hour,earned=0};data.buckets[#data.buckets+1]=bucket end
                bucket.earned+=increase
                while #data.buckets>24 do table.remove(data.buckets,1) end
            end
            data.wallet=wallet
        end
        local c=p.Character;local h=c and c:FindFirstChildOfClass('Humanoid')
        s.health=h and h.Health or 0
        return data
    end
    local function graph()
        local lines={};local maximum=1
        for _,b in data.buckets do maximum=math.max(maximum,b.earned) end
        for i=math.max(1,#data.buckets-7),#data.buckets do
            local b=data.buckets[i]
            lines[#lines+1]=string.format('H%02d %-12s %d F',b.hour+1,string.rep('█',math.floor(b.earned/maximum*12+.5)),b.earned)
        end
        return '```text\n'..(#lines>0 and table.concat(lines,'\n') or 'Waiting for wallet samples')..'\n```'
    end
    function s.payload(now)
        now=now or os.time();local hours=math.max((now-data.started)/3600,1/60)
        local b=e.GBBuilder;local a=e.GBKillAura;local n=e.GBEndlessNavigation;local m=e.GBMobilePerformance
        local fields={
            {name='💰 Session Francs',value=string.format('**%d F** earned · Wallet %s',data.earned,tostring(data.wallet or 'pending')),inline=true},
            {name='📈 Average / hour',value=string.format('**%.0f F/h** · %.1f h elapsed',data.earned/hours,(now-data.started)/3600),inline=true},
            {name='🗺️ Current run',value=tostring(workspace:GetAttribute('Map'))..' · Wave '..tostring(runner.wave or '?'),inline=false},
            {name='🛡️ Survival',value=string.format('HP %s · Deaths %d · Hops %d',tostring(s.health or '?'),runner.deaths or 0,runner.hops or 0),inline=true},
            {name='🔨 Construction',value=string.format('%d owned · %d full health',b and b.ownStructures or 0,b and b.fullHealthStructures or 0),inline=true},
            {name='⚔️ Combat / movement',value=string.format('%d hit requests · %d observed health drops\n%s',a and a.requests or 0,a and a.observedHealthDrops or 0,n and n.status or 'Starting'),inline=false},
            {name='⚡ Device',value=m and m.active and 'Mobile · lightweight, world visible' or 'Desktop · unchanged',inline=false},
            {name='Hourly earnings · last 8 sampled hours',value=graph(),inline=false}}
        return {username='Blackpowder • Field Report',allowed_mentions={parse={}},embeds={{
            title='✦ BLACKPOWDER  /  OPERATIONS',description='**Session performance report**\n'..tostring(runner.status or 'Running'),
            color=0x32D9BA,fields=fields,timestamp=os.date('!%Y-%m-%dT%H:%M:%SZ',now),
            footer={text='Wallet increases observed • current hour partial • requests ≠ confirmed kills'}}}}
    end
    function s.carry() return {webhook=url,interval=interval,data=data} end
    function s.tick()
        if stopped then return end
        local now=os.time()
        if now-lastSample>=15 then s.sample(now);lastSample=now end
        if not valid or type(requestFunction)~='function' or killed or busy or now<nextSend or now-lastSend<interval then return end
        busy=true;lastSend=now;s.status='Sending report'
        local payload=s.payload(now)
        task.spawn(function()
            local ok,response=pcall(function() return requestFunction({Url=url,Method='POST',Headers={['Content-Type']='application/json'},Body=http:JSONEncode(payload)}) end)
            busy=false;if stopped then return end
            local code=ok and type(response)=='table' and tonumber(response.StatusCode)
            if code and code>=200 and code<300 then s.sent+=1;failures=0;s.status='Report delivered'
            elseif code==401 or code==403 or code==404 then killed=true;s.status='Webhook unavailable; sending disabled'
            else
                failures=math.min(failures+1,6)
                local delay=math.min(3600,60*2^failures)
                if code==429 then pcall(function() delay=math.max(60,math.min(3600,tonumber(http:JSONDecode(response.Body).retry_after) or delay)) end) end
                nextSend=now+delay;lastSend=now-interval;s.status='Delivery deferred; retry later'
            end
        end)
    end
    function s.destroy() stopped=true end
    s.status=valid and (type(requestFunction)=='function' and 'Webhook ready' or 'Executor HTTP request unavailable') or 'Webhook disabled or invalid URL'
    return s
end
