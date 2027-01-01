local m=dofile('mod/DreamcorePersistentMP/interpolation.lua')
local function near(a,b) assert(math.abs(a-b)<1e-8, tostring(a)..' ~= '..tostring(b)) end
local current={x=0,y=0,z=0}; local target={x=100,y=50,z=10}
for _=1,6 do current=m.position(current,target,m.alpha(.016)) end
local once=m.position({x=0,y=0,z=0},target,m.alpha(.096))
near(current.x,once.x);near(current.y,once.y);near(current.z,once.z)
assert(m.yaw(179,-179,.5)==180)
local snapped=m.position({x=0,y=0,z=0},{x=2000,y=5,z=1},m.alpha(.016))
assert(snapped.x==2000 and snapped.y==5 and snapped.z==1)
near(m.alpha(-1),0)
near(m.alpha(5),m.alpha(.25))
print('interpolation tests passed')
