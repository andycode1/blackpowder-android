"""An arriving cuirassier cannot cancel ordinary preparation or overlap follow-through."""
import ast
from pathlib import Path
import subprocess
import tempfile

root=Path(__file__).resolve().parent.parent
tree=ast.parse((root/'tests/cuirassier_test.py').read_text())
setup=next(ast.literal_eval(n.value) for n in tree.body if isinstance(n,ast.Assign) and any(isinstance(t,ast.Name) and t.id=='setup' for t in n.targets))
checks=r'''
local tracks={}
local events={}
local function track(name,length)
    local t={Length=length,IsPlaying=false,Stopped=signal(),name=name}
    function t.Stopped:Once(fn)
        local c;c=self:Connect(function(...) c:Disconnect();fn(...) end);return c
    end
    function t:Play(_,_,speed)
        assert(not self.IsPlaying,'must not restart '..self.name)
        self.IsPlaying=true;events[#events+1]={name=self.name,time=now}
        task.delay(self.Length/speed,function() if self.IsPlaying then self.IsPlaying=false;self.Stopped:Fire() end end)
    end
    function t:Stop() self.IsPlaying=false;self.Stopped:Fire() end
    tracks[name]=t;return t
end
track('PrepareDown',0.2);track('HoldUp',20);track('SwingDown',1.05)
track('PrepareLeft',0.2);track('HoldLeft',20);track('SwingLeft',1.05)
local controller={tool=tool,equipped=true,player=player,character=character,dirs={Up=true,Left=true},swingType='Up',animations=tracks}
filtergc=function() return {controller} end
local ordinary=spawn('Normal',4)
loadAura();local s=env.GBKillAura
advance(0.1)
assert(s.attackInProgress,'ordinary preparation owns the action')
local enemy=spawn('Cuirassier',4)
advance(0.5)
assert((s.guardDeferred or 0)>0,'new guard must defer instead of interrupting preparation')
assert(#swings()==1 and swings()[1][2]=='Over','ordinary preparation must finish into its ordinary swing')
assert(tracks.SwingDown.IsPlaying,'ordinary follow-through is playing')
advance(0.5)
assert(#swings()==1 and tracks.SwingDown.IsPlaying,'no overlapping guard swing during follow-through')
advance(1)
assert(not tracks.SwingDown.IsPlaying,'ordinary visual completes naturally')
assert(s.cuirassierActive,'guard can take ownership after ordinary recovery')
assert(not s.lastAnimationError and not s.lastError,'handoff must not raise runtime errors')
s.destroy()
print('Ordinary preparation, complete follow-through and deferred guard handoff passed')
'''
with tempfile.TemporaryDirectory(prefix='swing-handoff-') as directory:
    path=Path(directory)/'checks.luau'
    path.write_text((root/'tests/runtime_mock.luau').read_text()+setup+'\nloadAura=function()\n'+(root/'gb_kill_aura.lua').read_text()+'\nend\n'+checks)
    subprocess.run(['luau',str(path)],check=True)
