"""Embed the same choke geometry used by private map surveys."""
from pathlib import Path
root=Path(__file__).resolve().parent.parent
path=root/'gb_builder.lua'
source=path.read_text()
begin='-- BEGIN CHOKE GEOMETRY\n'
end='-- END CHOKE GEOMETRY\n'
chunk=begin+'local Chokes=(function()\n'+(root/'choke_geometry.luau').read_text()+'\nend)()\n'+end
if begin in source:
    a,rest=source.split(begin,1);_,b=rest.split(end,1)
    source=a+chunk+b
else:
    assert source.count('-- CHOKE_GEOMETRY')==1
    source=source.replace('-- CHOKE_GEOMETRY\n',chunk)
path.write_text(source)
source=path.read_text()
begin='-- BEGIN CHOKE SITES\n';end='-- END CHOKE SITES\n'
chunk=begin+'local ChokeSites=(function()\n'+(root/'choke_sites.luau').read_text()+'\nend)()\n'+end
if begin in source:
    a,rest=source.split(begin,1);_,b=rest.split(end,1);source=a+chunk+b
else:
    assert source.count('-- CHOKE_SITES')==1
    source=source.replace('-- CHOKE_SITES\n',chunk)
path.write_text(source)

source=path.read_text()
begin='-- BEGIN CHOKE PLANNER\n';end='-- END CHOKE PLANNER\n'
chunk=begin+'local ChokePlanner=(function()\n'+(root/'choke_planner.luau').read_text()+'\nend)()\n'+end
if begin in source:
    a,rest=source.split(begin,1);_,b=rest.split(end,1);source=a+chunk+b
else:
    assert source.count('-- CHOKE_PLANNER')==1
    source=source.replace('-- CHOKE_PLANNER\n',chunk)
path.write_text(source)
