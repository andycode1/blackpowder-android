-- Geometry only: a nearby building is not proof of a useful choke.
local Chokes={}
local function horizontal(v) return Vector3.new(v.X,0,v.Z) end
function Chokes.inspect(point,forward,world)
    forward=horizontal(forward)
    if forward.Magnitude<.1 then return nil,'no approach direction' end
    forward=forward.Unit
    local right=Vector3.new(-forward.Z,0,forward.X)
    local floor=world.floor(point)
    if not floor or floor.Normal.Y<.85 then return nil,'no level passage floor' end
    local center=Vector3.new(point.X,floor.Position.Y,point.Z)
    local distances,parts={},{}
    for index,sign in {-1,1} do
        local far,part=0,nil
        for _,height in {1.5,3.8} do
            local hit=world.ray(center+Vector3.new(0,height,0),right*sign*24)
            if not hit or math.abs(hit.Normal.Y)>.35 or math.abs(hit.Normal:Dot(right))<.6 then return nil,'open or low end' end
            if hit.Distance>far then far=hit.Distance;part=hit.Instance end
        end
        distances[index]=far;parts[index]=part
        -- A freestanding post is not a choke. The map wall must continue
        -- laterally past the proposed end, at both body and head height.
        for _,outward in {1.5,4,7} do
            for _,height in {1.5,3.8} do
                local outside=center+right*sign*(far+outward)+Vector3.new(0,height,0)
                if not world.solid(outside,Vector3.new(.8,.9,2)) then return nil,'walk-around end' end
            end
        end
    end
    local left,rightDistance=distances[1],distances[2]
    local width=left+rightDistance
    if width<3.5 or width>24 then return nil,'passage too narrow or wide' end
    local midpoint=center+right*((rightDistance-left)/2)
    for step=0,math.ceil(width/2) do
        local x=-width/2+.6+(width-1.2)*step/math.max(1,math.ceil(width/2))
        local at=midpoint+right*x
        local support=world.floor(at)
        if not support or support.Normal.Y<.85 or math.abs(support.Position.Y-center.Y)>1.2 then return nil,'broken passage floor' end
    end
    for _,sign in {-1,1} do
        local at=midpoint+forward*sign*4
        local support=world.floor(at)
        if not support or support.Normal.Y<.85 or math.abs(support.Position.Y-center.Y)>2
            or world.solid(at+Vector3.new(0,2.5,0),Vector3.new(1.6,3,1.6)) then return nil,'dead-end or obstructed passage' end
    end
    return {center=midpoint,forward=forward,right=right,width=width,left=-width/2,rightEdge=width/2,
        leftWall=parts[1],rightWall=parts[2]}
end

function Chokes.gaps(left,right,intervals)
    local ordered={}
    for _,span in intervals do
        if span[2]>left and span[1]<right then ordered[#ordered+1]={math.max(left,span[1]),math.min(right,span[2])} end
    end
    table.sort(ordered,function(a,b) return a[1]<b[1] end)
    local result,cursor={},left
    for _,span in ordered do
        if span[1]>cursor then result[#result+1]={cursor,span[1]} end
        cursor=math.max(cursor,span[2])
    end
    if cursor<right then result[#result+1]={cursor,right} end
    return result
end

function Chokes.fill(gap,kinds,capacity)
    local width=gap[2]-gap[1]
    if width<=.75 then return {} end
    local stake,barricade=kinds.Stakes,kinds.Barricade
    local best,score
    for stakes=0,math.min(capacity,6) do
        for walls=0,math.min(capacity-stakes,6) do
            local n=stakes+walls
            if n>0 and (stakes==0 or stake) and (walls==0 or barricade) then
                local occupied=stakes*(stake or 0)+walls*(barricade or 0)
                local space=(width-occupied)/(n+1)
                if space>=.18 and space<=.75 then
                    local cost=walls*1.5+n*.1+space*.05
                    if not score or cost<score then
                        best={stakes=stakes,walls=walls,space=space};score=cost
                    end
                end
            end
        end
    end
    if not best then return nil end
    local result,cursor={},gap[1]+best.space
    for _,entry in {{'Stakes',best.stakes},{'Barricade',best.walls}} do
        for _=1,entry[2] do
            local size=kinds[entry[1]]
            result[#result+1]={kind=entry[1],offset=cursor+size/2}
            cursor+=size+best.space
        end
    end
    return result
end
return Chokes
