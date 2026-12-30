-- Working on your own car with the toolbox. The server chose the car and decides at the end whether it is repaired.
local ENGINE = { dict = 'mini@repair', clip = 'fixing_a_ped' }
local KNEEL = { dict = 'anim@amb@clubhouse@tutorial@bkr_tut_ig3@', clip = 'machinic_loop_mechandplayer' }
local BLOCKED = { 24, 25, 73, 140, 141, 142, 257, 263 } -- fighting, and X (stops the work)

-- Metres between a place and the outside of a car.
local function gapTo(veh, pos)
    local low, high = GetModelDimensions(GetEntityModel(veh))
    local p = GetOffsetFromEntityGivenWorldCoords(veh, pos.x, pos.y, pos.z)
    local x, y = math.max(low.x - p.x, 0.0, p.x - high.x), math.max(low.y - p.y, 0.0, p.y - high.y)
    return math.sqrt(x * x + y * y)
end

local function work(veh)
    local ped, C = PlayerPedId(), Config.Toolbox
    if IsPedInAnyVehicle(ped, false) or gapTo(veh, GetEntityCoords(ped)) > C.Reach then
        M.notify('err_car_far', 'error')
        return false
    end
    -- At the engine the bonnet is opened; anywhere else the player kneels next to the car.
    local at, look, door = M.point(veh, 'bonnet')
    local pos = GetEntityCoords(ped)
    local engine = door ~= nil and #(vector2(pos.x, pos.y) - vector2(at.x, at.y)) < 1.8
    local anim = engine and ENGINE or KNEEL
    if not engine then look = GetEntityCoords(veh) end
    local opened = engine and GetVehicleDoorAngleRatio(veh, door) < 0.1 and M.control(veh)
    if opened then SetVehicleDoorOpen(veh, door, false, false) end
    TaskTurnPedToFaceCoord(ped, look.x, look.y, look.z, 700)
    Wait(700)
    if M.loadAnim(anim.dict) then TaskPlayAnim(ped, anim.dict, anim.clip, 4.0, -4.0, -1, 1, 0.0, false, false, false) end

    local start, total, stopped = GetGameTimer(), C.Seconds * 1000, false
    while not stopped and GetGameTimer() - start < total do
        Wait(0)
        for _, c in ipairs(BLOCKED) do DisableControlAction(0, c, true) end
        M.help('help_working')
        M.progress(math.min(1.0, (GetGameTimer() - start) / total))
        stopped = IsEntityDead(ped) or IsPedRagdoll(ped) or not DoesEntityExist(veh) or IsDisabledControlJustPressed(0, 73)
            or gapTo(veh, GetEntityCoords(ped)) > C.Reach + 1.0
    end
    if not IsEntityDead(ped) then StopAnimTask(ped, anim.dict, anim.clip, 2.0) end
    RemoveAnimDict(anim.dict)
    if opened and DoesEntityExist(veh) and NetworkHasControlOfEntity(veh) then SetVehicleDoorShut(veh, door, false) end
    if stopped then M.notify('work_stopped', 'warn') end
    return not stopped
end

RegisterNetEvent('rsg-mechanic:client:toolbox', function(net)
    CreateThread(function()
        local veh = M.vehicle(net)
        if M.busy or not veh then
            Callback.await('toolboxStop')
            return M.notify('err_generic', 'error')
        end
        M.busy = true
        local ok, done = pcall(work, veh)
        if not ok then print(('^1[rsg-mechanic] %s^0'):format(done)) end
        if ok and done then M.request('toolboxDone') else Callback.await('toolboxStop') end
        M.busy = false
    end)
end)
