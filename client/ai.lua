-- The AI mechanic (breakdown service). The game of the customer makes and drives it; the server decides when it is sent, takes the
-- money and has the car repaired.
local Ai = Config.Ai
local current -- the trip being run
local trips = {} -- everything that still has to be removed when the resource stops
local ENGINE = { dict = 'mini@repair', clip = 'fixing_a_ped' }
local WHEEL = { dict = 'anim@amb@clubhouse@tutorial@bkr_tut_ig3@', clip = 'machinic_loop_mechandplayer' }
local WHEELS = { { 'wheel_lf', 0 }, { 'wheel_rf', 1 }, { 'wheel_lr', 4 }, { 'wheel_rr', 5 } }

local function there(ent) return ent ~= nil and ent ~= 0 and DoesEntityExist(ent) end
local function flat(a, b) return #(vector2(a.x, a.y) - vector2(b.x, b.y)) end

local function loadModel(name)
    local model = joaat(name)
    if not IsModelInCdimage(model) then print(('[rsg-mechanic] model "%s" does not exist in the game: check Config.Ai'):format(name)) return end
    RequestModel(model)
    local limit = GetGameTimer() + 8000
    while not HasModelLoaded(model) and GetGameTimer() < limit do Wait(0) end
    return HasModelLoaded(model) and model or nil
end

local function remove(ent)
    if there(ent) then
        SetEntityAsMissionEntity(ent, true, true)
        DeleteEntity(ent)
    end
end

-- A place on the road close to the car, but not on top of it: a car that breaks down usually stands on the road itself.
local function parkNear(pos)
    for n = 1, 20 do
        local found, node, heading = GetNthClosestVehicleNodeWithHeading(pos.x, pos.y, pos.z, n, 1, 3.0, 0)
        if found and flat(node, pos) >= Ai.ParkGap and math.abs(node.z - pos.z) < 8.0 and not IsAnyVehicleNearPoint(node.x, node.y, node.z, 3.5) then
            return node, heading
        end
    end
end

local function findSpawn(pos)
    local range = Ai.SpawnDistance
    for _ = 1, 20 do
        local angle, dist = math.random() * 2 * math.pi, range.min + math.random() * (range.max - range.min)
        local found, node, heading = GetClosestVehicleNodeWithHeading(pos.x + math.cos(angle) * dist, pos.y + math.sin(angle) * dist, pos.z, 1, 3.0, 0)
        if found then
            local gap = flat(node, pos)
            if gap > range.min * 0.6 and gap < range.max * 1.5 and not IsAnyVehicleNearPoint(node.x, node.y, node.z, 4.0) then return node, heading end
        end
    end
end

local function prepare(ped)
    SetEntityAsMissionEntity(ped, true, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedFleeAttributes(ped, 0, false)
    SetPedCanBeDraggedOut(ped, false)
    SetPedKeepTask(ped, true)
    SetEntityInvincible(ped, true) -- nobody can stop the help from coming
    SetNetworkIdCanMigrate(NetworkGetNetworkIdFromEntity(ped), false)
end

local function placeAt(ped, at, near)
    local found, z = GetGroundZFor_3dCoord(at.x, at.y, near.z + 1.0, false)
    if not found or math.abs(z - near.z) > 2.5 then z = near.z - 0.5 end
    ClearPedTasksImmediately(ped)
    SetEntityCoords(ped, at.x, at.y, z, false, false, false, false)
end

-- Drives to the car. Returns when the truck is there, or cannot get any closer.
local function drive(me, car)
    local veh, start, park, heading = me.veh, GetEntityCoords(car), me.park, me.heading
    local function go() TaskVehicleDriveToCoordLongrange(me.ped, veh, park.x, park.y, park.z, Ai.Speed, Ai.DrivingStyle, 5.0) end
    go()
    local deadline, stuck, arrived = GetGameTimer() + Ai.DriveSeconds * 1000, 0, false
    while current == me and not arrived and GetGameTimer() < deadline and stuck < Ai.StuckSeconds do
        Wait(500)
        if not there(veh) or not there(me.ped) or not there(car) or not IsVehicleDriveable(veh, false) then break end
        local at, p, speed = GetEntityCoords(veh), GetEntityCoords(car), GetEntitySpeed(veh)
        M.aiDist = flat(at, p)
        if flat(p, start) > 20.0 then -- the customer drove on
            start = p
            local node, h = parkNear(p)
            if node then park, heading = node, h go() end
        end
        arrived = flat(at, park) < 8.0 or (flat(at, p) < 20.0 and speed < 3.0)
        stuck = speed < 0.6 and stuck + 0.5 or 0
    end
    if current ~= me or not there(veh) or not there(car) then return end
    -- Held up further away than the mechanic would walk: the truck is put on the road next to the car.
    if not arrived and flat(GetEntityCoords(veh), GetEntityCoords(car)) > Ai.MaxWalk and not IsAnyVehicleNearPoint(park.x, park.y, park.z, 3.5) then
        SetEntityCoords(veh, park.x, park.y, park.z, false, false, false, false)
        SetEntityHeading(veh, heading)
        SetVehicleOnGroundProperly(veh)
    end
    if there(me.ped) then
        TaskVehicleTempAction(me.ped, veh, 27, 4000) -- brake
        local limit = GetGameTimer() + 3000
        while there(veh) and GetEntitySpeed(veh) > 0.5 and GetGameTimer() < limit do Wait(100) end
        SetVehicleIndicatorLights(veh, 0, true)
        SetVehicleIndicatorLights(veh, 1, true)
        TaskLeaveVehicle(me.ped, veh, 0)
        limit = GetGameTimer() + 5000
        while there(me.ped) and IsPedInAnyVehicle(me.ped, false) and GetGameTimer() < limit do Wait(100) end
    end
end

-- Walks to where a step of the work is done. Somebody who cannot get there in time is put there. Returns false when the trip is over.
local function walk(me, car, step)
    local limit, nextTask = GetGameTimer() + Ai.WalkSeconds * 1000, 0
    while true do
        if current ~= me or not there(me.ped) or not there(car) then return false end
        local at, look = M.point(car, step)
        local pos = GetEntityCoords(me.ped)
        local gap = flat(pos, at)
        if gap < 0.9 and math.abs(pos.z - at.z) < 2.5 then
            ClearPedTasks(me.ped)
            TaskTurnPedToFaceCoord(me.ped, look.x, look.y, look.z, 700)
            Wait(700)
            return true
        end
        if GetEntitySpeed(car) < 1.0 and (gap > Ai.MaxWalk or GetGameTimer() > limit) then
            placeAt(me.ped, at, GetEntityCoords(car))
            nextTask = 0
        elseif GetGameTimer() > nextTask then
            nextTask = GetGameTimer() + 3000
            TaskFollowNavMeshToCoord(me.ped, at.x, at.y, at.z, gap > 8.0 and 2.0 or 1.0, -1, 0.4, 0, 0.0)
        end
        Wait(200)
    end
end

-- Asks the server until it agrees: it has to see the mechanic next to a car that stands still. Returns false when the call is over.
local function ask(me, car, name)
    for _ = 1, 30 do
        if current ~= me or not there(me.ped) then return false end
        local res = Callback.await(name, me.id, NetworkGetNetworkIdFromEntity(me.ped))
        if res and res.ok then return true end
        if res and res.err ~= 'err_generic' and res.err ~= 'err_moving' and res.err ~= 'err_car_far' then return false end
        Wait(1000)
        if res and res.err == 'err_car_far' and not walk(me, car, 'bonnet') then return false end
    end
    return false
end

local function work(me, car, step)
    if not walk(me, car, step) then return false end
    local anim = step == 'bonnet' and ENGINE or WHEEL
    local _, _, door = M.point(car, step)
    local opened = door and IsVehicleSeatFree(car, -1) and GetVehicleDoorAngleRatio(car, door) < 0.1 and M.control(car)
    if opened then SetVehicleDoorOpen(car, door, false, false) end
    if M.loadAnim(anim.dict) and there(me.ped) then TaskPlayAnim(me.ped, anim.dict, anim.clip, 4.0, -4.0, -1, 1, 0.0, false, false, false) end
    local limit = GetGameTimer() + Ai.StepSeconds * 1000
    while current == me and there(me.ped) and GetGameTimer() < limit do Wait(200) end
    if there(me.ped) then StopAnimTask(me.ped, anim.dict, anim.clip, 2.0) end
    if opened and there(car) and NetworkHasControlOfEntity(car) then SetVehicleDoorShut(car, door, false) end
    return current == me
end

-- Returns true when the car was repaired.
local function run(me)
    local car = M.vehicle(me.net)
    local pedModel = loadModel(Ai.Ped)
    if not car or not pedModel then return false end
    local start = GetEntityCoords(car)
    local spawn, heading
    if not me.indoor then
        me.park, me.heading = parkNear(start)
        if me.park then spawn, heading = findSpawn(start) end
    end
    local vehModel = spawn and loadModel(Ai.Vehicle)
    if current ~= me then return false end

    if vehModel then
        me.veh = CreateVehicle(vehModel, spawn.x, spawn.y, spawn.z, heading, true, true)
        SetModelAsNoLongerNeeded(vehModel)
    end
    if there(me.veh) then
        local veh = me.veh
        SetEntityAsMissionEntity(veh, true, true)
        SetNetworkIdCanMigrate(NetworkGetNetworkIdFromEntity(veh), false)
        SetVehicleOnGroundProperly(veh)
        SetVehicleEngineOn(veh, true, true, false)
        SetVehicleDoorsLockedForAllPlayers(veh, true) -- the mechanic still gets in and out
        me.ped = CreatePedInsideVehicle(veh, 26, pedModel, -1, true, true)
        if there(me.ped) then
            prepare(me.ped)
            SetDriverAbility(me.ped, 1.0)
            SetDriverAggressiveness(me.ped, 0.0)
            me.blip = AddBlipForEntity(veh)
            SetBlipSprite(me.blip, Config.Blip and Config.Blip.sprite or 446)
            SetBlipColour(me.blip, 3)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentSubstringPlayerName(L('ai_name'))
            EndTextCommandSetBlipName(me.blip)
            drive(me, car)
        end
    else
        me.veh = nil
        local limit = GetGameTimer() + Ai.IndoorSeconds * 1000
        while current == me and GetGameTimer() < limit do Wait(250) end
    end
    M.aiDist = nil
    if current ~= me or not there(car) then return false end

    if not there(me.ped) then
        local at = M.point(car, 'bonnet')
        me.ped = CreatePed(26, pedModel, at.x, at.y, at.z, 90.0, true, true)
        local limit = GetGameTimer() + 2000
        while not there(me.ped) and GetGameTimer() < limit do Wait(0) end
        if not there(me.ped) then return false end
        prepare(me.ped)
        placeAt(me.ped, at, GetEntityCoords(car))
    end
    SetModelAsNoLongerNeeded(pedModel)

    if not walk(me, car, 'bonnet') or not ask(me, car, 'aiStart') then return false end
    local steps = { 'bonnet' }
    for _, w in ipairs(WHEELS) do
        if #steps < Ai.MaxSteps and IsVehicleTyreBurst(car, w[2], false) then steps[#steps + 1] = w[1] end
    end
    for _, step in ipairs(steps) do if not work(me, car, step) then return false end end
    return ask(me, car, 'aiDone')
end

-- The mechanic goes back to the truck and drives off; both are removed out of sight.
local function leave(me)
    if me.blip and DoesBlipExist(me.blip) then RemoveBlip(me.blip) end
    local ped, veh = me.ped, me.veh
    if not there(ped) then return remove(veh) end
    ClearPedTasks(ped)
    local hasVeh = there(veh) and IsVehicleDriveable(veh, false) and #(GetEntityCoords(veh) - GetEntityCoords(ped)) < 100.0
    if hasVeh then
        if not IsPedInVehicle(ped, veh, false) then TaskEnterVehicle(ped, veh, 25000, -1, 1.0, 1, 0) end
        local limit = GetGameTimer() + 25000
        while there(ped) and there(veh) and not IsPedInVehicle(ped, veh, false) and GetGameTimer() < limit do Wait(500) end
        if there(ped) and there(veh) and IsPedInVehicle(ped, veh, false) then
            SetVehicleIndicatorLights(veh, 0, false)
            SetVehicleIndicatorLights(veh, 1, false)
            TaskVehicleDriveWander(ped, veh, 15.0, 786603)
        end
    else
        TaskWanderStandard(ped, 10.0, 10)
    end
    local limit = GetGameTimer() + (hasVeh and 40000 or 6000)
    while there(ped) and GetGameTimer() < limit and #(GetEntityCoords(ped) - GetEntityCoords(PlayerPedId())) < 120.0 do Wait(1000) end
    remove(ped)
    remove(veh)
end

RegisterNetEvent('rsg-mechanic:client:ai', function(info)
    local me = { id = info.id, net = info.net, indoor = info.indoor }
    current = me
    trips[me] = true
    CreateThread(function()
        local ok, done = pcall(run, me)
        if not ok then print(('^1[rsg-mechanic] AI mechanic: %s^0'):format(done)) end
        if current == me then
            current, M.aiDist = nil, nil
            if not ok or not done then Callback.await('aiFailed', me.id) end -- closes the call when it is still open
        end
        pcall(leave, me)
        trips[me] = nil
    end)
end)

-- Called by client/main.lua when the call is closed.
function M.stopAi() current, M.aiDist = nil, nil end

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for me in pairs(trips) do
        if me.blip and DoesBlipExist(me.blip) then RemoveBlip(me.blip) end
        remove(me.ped)
        remove(me.veh)
    end
end)
