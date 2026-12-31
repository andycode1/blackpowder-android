"""Exercise each bundled animation function without running gameplay code."""
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
HARNESS = r'''
local function harness(prefix)
    local h={charging=false,plays={}}
    local Enum={AnimationPriority={Action3='Action3'}}
    local env={}
    local state={enabled=true,animations=true,animationSpeedScale=1,swingAnimations=0}
    env.GBKillAura=state
    local character={}
    function character:HasTag(tag) return tag=='Charging' and h.charging end
    local player={Character=character}
    local config={GetAttribute=function() return 1 end}
    local tool={Parent=character,FindFirstChild=function() return config end}
    local tracks={}
    local function signal()
        local callbacks={}
        return {
            Once=function(_,callback)
                local c={connected=true}
                function c:Disconnect() self.connected=false end
                callbacks[#callbacks+1]={connection=c,callback=callback}
                return c
            end,
            Fire=function()
                local pending=callbacks;callbacks={}
                for _,entry in ipairs(pending) do
                    if entry.connection.connected then entry.callback() end
                end
            end,
        }
    end
    for _,name in ipairs({'PrepareDown','PrepareThrust','PrepareLeft','PrepareRight',
        'HoldUp','HoldThrust','HoldLeft','HoldRight','SwingDown','Thrust','SwingLeft','SwingRight',
        'ChargePrepareLeft','ChargePrepareRight','ChargeHoldLeft','ChargeHoldRight',
        'ChargeSwingLeft','ChargeSwingRight'}) do
        local key=prefix..name
        local track={Length=1,IsPlaying=false,Stopped=signal(),name=key,plays=0}
        function track:Play(_,_,speed)
            self.IsPlaying=true;self.plays+=1;self.speed=speed
            h.plays[#h.plays+1]=self.name
        end
        function track:Stop() self.IsPlaying=false;self.Stopped:Fire() end
        tracks[key]=track
    end
    local controller={player=player,tool=tool,character=character,equipped=true,
        dirs={Up=true,Down=true,Left=true,Right=true},swingType='Down',
        preAnimText=prefix,animations=tracks,Stats={}}
    local function filtergc() return {controller} end
    local function rotationBlocked() return h.blocked==true end
    local activeSwingTrack
    local preparationTracks,preparationConnection={},nil
    local preparationToken=0
    local function stopPreparation()
        preparationToken+=1
        if preparationConnection then preparationConnection:Disconnect();preparationConnection=nil end
        for _,track in ipairs(preparationTracks) do track:Stop() end
        preparationTracks={}
    end
    local function number(value,fallback,low,high)
        if type(value)~='number' or value~=value then value=fallback end
        return math.clamp(value,low,high)
    end
__ANIMATION_FUNCTION__
    h.state,h.tool,h.controller,h.tracks=state,tool,controller,tracks
    h.animate=animateSwing
    h.cancel=stopPreparation
    return h
end

local h=harness('')
h.charging=true
assert(h.animate(h.tool,'Down',true,.4)=='Down','charge visuals preserve the requested direction')
assert(h.tracks.ChargePrepareLeft.IsPlaying,h.state.lastAnimationError or 'Down uses an existing charge prepare track')
h.tracks.ChargePrepareLeft:Stop()
assert(h.tracks.ChargeHoldLeft.IsPlaying,'charge hold matches the preparation side')
h.animate(h.tool,'Down',false)
assert(h.tracks.ChargeSwingLeft.IsPlaying and not h.tracks.ChargeHoldLeft.IsPlaying,
    'charge swing matches the prepared side and releases its hold')
assert(h.controller.swingType=='Down','animation playback preserves the controller selection')
assert(h.tracks.ChargeSwingLeft.speed==1.25,'charge playback uses the charge animation speed')
h.tracks.ChargeSwingLeft:Stop()
h.animate(h.tool,'Down',true,.4)
assert(h.tracks.ChargePrepareRight.IsPlaying,'successive vertical-input charge visuals alternate sides')
h.tracks.ChargePrepareRight:Stop();h.animate(h.tool,'Down',false)
assert(h.tracks.ChargeSwingRight.IsPlaying,'second charge swing keeps its preparation side')
h.tracks.ChargeSwingRight:Stop();h.charging=false
h.animate(h.tool,'Down',true,.4)
assert(h.tracks.PrepareThrust.IsPlaying,'charge expiry restores ordinary Down preparation')
h.tracks.PrepareThrust:Stop();h.animate(h.tool,'Down',false)
assert(h.tracks.Thrust.IsPlaying,'charge expiry restores the selected normal swing')
assert(h.tracks.Thrust.speed==1,'ordinary playback speed is restored')

for _,prefix in ipairs({'','Flipped_'}) do
    for _,side in ipairs({'Left','Right'}) do
        h=harness(prefix);h.charging=true;h.controller.swingType=side
        h.animate(h.tool,side,true,.4)
        assert(h.tracks[prefix..'ChargePrepare'..side].IsPlaying,'side/prefix charge prepare selection')
        h.tracks[prefix..'ChargePrepare'..side]:Stop();h.animate(h.tool,side,false)
        assert(h.tracks[prefix..'ChargeSwing'..side].IsPlaying,'side/prefix charge swing selection')
        assert(not h.state.lastAnimationError,h.state.lastAnimationError)
    end
end

h=harness('');h.charging=true;h.controller.swingType='Up'
h.animate(h.tool,'Up',true,.4);h.tracks.ChargePrepareLeft:Stop()
h.animate(h.tool,'Up',false)
assert(h.tracks.ChargeSwingLeft.IsPlaying,'Up also selects a complete charge animation family')
h=harness('');h.charging=true;h.controller.swingType='Right'
h.animate(h.tool,'Down',false)
assert(h.tracks.ChargeSwingRight.IsPlaying,'charge uses the controller side when preparation began before charge')

h=harness('');h.animate(h.tool,'Down',true,.4);h.charging=true
h.tracks.PrepareThrust:Stop()
assert(h.tracks.ChargeHoldLeft.IsPlaying,'charge beginning during preparation refreshes the hold')
h.animate(h.tool,'Down',false)
assert(h.tracks.ChargeSwingLeft.IsPlaying,'charge beginning during preparation selects charge swing')
h=harness('');h.charging=true;h.animate(h.tool,'Down',true,.4);h.charging=false
h.tracks.ChargePrepareLeft:Stop()
assert(h.tracks.HoldThrust.IsPlaying,'charge ending during preparation refreshes the hold')
h.animate(h.tool,'Down',false)
assert(h.tracks.Thrust.IsPlaying,'charge ending during preparation selects normal swing')

h=harness('');h.charging=true;h.tracks.ChargeSwingLeft=nil
h.animate(h.tool,'Down',true,.4)
assert(h.tracks.PrepareThrust.IsPlaying,'incomplete charge animation sets use normal tracks consistently')
h.tracks.PrepareThrust:Stop();h.animate(h.tool,'Down',false)
assert(h.tracks.Thrust.IsPlaying and not h.state.lastAnimationError,'partial sets stay usable')
h=harness('');h.charging=true;h.controller.Stats.ThrustCharge='BayonetCharge'
h.animate(h.tool,'Down',true,.4)
assert(h.tracks.PrepareThrust.IsPlaying,'dedicated thrust-charge weapons retain their own animation path')
h=harness('');h.charging=true;h.animate(h.tool,'Down',true,.4)
h.cancel();h.tracks.ChargePrepareLeft.Stopped:Fire()
assert(not h.tracks.ChargeHoldLeft.IsPlaying,'canceled preparations cannot restart a hold')
h=harness('');h.charging=true;h.animate(h.tool,'Down',true,.4);h.blocked=true
h.tracks.ChargePrepareLeft:Stop()
assert(not h.tracks.ChargeHoldLeft.IsPlaying,'a grab or treatment cannot start a queued hold')
local played=#h.plays;h.animate(h.tool,'Down',false)
assert(#h.plays==played,'queued swings yield their animation while the character is restrained')
print('PASS: __SOURCE_NAME__ charge animation selection, transitions, prefixes, fallback and cancellation')
'''


with tempfile.TemporaryDirectory(prefix='charge-animation-') as directory:
    for source_name in ('sapper loader.lua', 'gb_kill_aura.lua', 'endless runner.lua'):
        source = (ROOT / source_name).read_text()
        start = source.index('local animationTool,animationController,animationChecked')
        end = source.index('-- A prepared side swing', start)
        program = HARNESS.replace('__ANIMATION_FUNCTION__', source[start:end])
        program = program.replace('__SOURCE_NAME__', source_name)
        script = Path(directory) / 'check.luau'
        script.write_text(program)
        subprocess.run(['luau', str(script)], check=True)
