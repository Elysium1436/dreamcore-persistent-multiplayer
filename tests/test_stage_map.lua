local catalog = dofile("mod/DreamcorePersistentMP/stage_map.lua")
for _, stage in ipairs(catalog.stages) do
    assert(catalog.for_id(stage.id) == stage)
    assert(catalog.for_world("World " .. stage.path .. "." .. stage.path:match("([^/]+)$")) == stage)
    assert(catalog.for_world(stage.path:upper()) == stage)
end
assert(catalog.for_world("World /Game/Valen/Maps/RayTraceTest_Map.RayTraceTest_Map") == nil)
assert(catalog.for_world("World /Engine/Transient.World_0") == nil)
assert(catalog.for_world("World /Game/Maps/Dreampools/Sublevels/Basement/B_02.B_02") == nil)
assert(catalog.for_world("World /Game/Maps/Dreampools/DreampoolsExtra.DreampoolsExtra") == nil)
assert(catalog.for_world(nil) == nil)
assert(catalog.for_id("signal_core") == nil)
print("stage-map tests passed")
