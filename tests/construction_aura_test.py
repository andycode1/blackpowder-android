"""Construction intent defers new actions without interrupting a real swing."""
import ast
from pathlib import Path
import subprocess
import tempfile
root=Path(__file__).resolve().parent.parent
tree=ast.parse((root/'tests/cuirassier_test.py').read_text())
setup=next(ast.literal_eval(n.value) for n in tree.body if isinstance(n,ast.Assign) and any(isinstance(t,ast.Name) and t.id=='setup' for t in n.targets))
checks=r'''
local tracks={}
local swingStops=0
local function track(name,length)
    local t={Length=length,IsPlaying=false,Stopped=signal()}
    function t.Stopped:Once(fn) local c;c=self:Connect(function(...) c:Disconnect();fn(...) end);return c end
    function t:Play(_,_,speed)
        self.IsPlaying=true
        task.delay(self.Length/speed,function() if self.IsPlaying then self.IsPlaying=false;self.Stopped:Fire() end end)
    end
    function t:Stop() if name=='SwingDown' and self.IsPlaying then swingStops+=1 end;self.IsPlaying=false;self.Stopped:Fire() end
    tracks[name]=t
end
track('PrepareDown',.2);track('HoldUp',20);track('SwingDown',1.05)
filtergc=function() return {{tool=tool,equipped=true,player=player,character=character,dirs={Up=true},swingType='Up',animations=tracks}} end
local ordinary=spawn('Normal',4)
local intent=true
env.GBBuilder={wantsBuild=function() return intent end}
loadAura();local s=env.GBKillAura
advance(.1)
assert(#calls==0 and not s.isActionBusy() and s.status=='Yielding to safe construction','certified construction window prevents a new attack cycle')
intent=false;advance(.1)
assert(s.attackInProgress and s.isActionBusy(),'immediate threat releases construction intent and begins defense')
intent=true;advance(.5)
assert(#swings()==1 and tracks.SwingDown.IsPlaying and s.isActionBusy(),'intent cannot cancel preparation or swing')
advance(.5)
assert(tracks.SwingDown.IsPlaying and swingStops==0,'ordinary follow-through plays at normal length')
advance(1)
assert(#swings()==1 and not s.isActionBusy() and swingStops==0,'no overlapping action starts after recovery while construction is wanted')
assert(s.status=='Yielding to safe construction')
s.destroy();ordinary.agent:Destroy()
intent=false
local cuirassier=spawn('Cuirassier',4)
loadAura();s=env.GBKillAura;advance(.1)
assert(s.cuirassierActive and s.isActionBusy(),'guard owns its current action')
intent=true;advance(.1)
assert(s.cuirassierActive and s.isActionBusy(),'construction intent never tears down an active guard')
s.destroy()
print('Construction intent, new-cycle deferral, ordinary follow-through and active guard ownership passed')
'''
with tempfile.TemporaryDirectory(prefix='construction-aura-') as directory:
    path=Path(directory)/'checks.luau'
    path.write_text((root/'tests/runtime_mock.luau').read_text()+setup+'\nloadAura=function()\n'+(root/'gb_kill_aura.lua').read_text()+'\nend\n'+checks)
    subprocess.run(['luau',str(path)],check=True)
