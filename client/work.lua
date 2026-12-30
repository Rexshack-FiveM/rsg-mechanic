-- Working on a car: where to stand, the animations and the skill checks, the driver of a breakdown, and the drive to the owner.
local W = Config.Workshop
local run = 0           -- goes up whenever the job changes; old threads see it and stop
local running           -- id of the job being shown
local customer          -- the driver standing next to a breakdown
local ENGINE = { dict = 'mini@repair', clip = 'fixing_a_ped' }
local WHEEL = { dict = 'anim@amb@clubhouse@tutorial@bkr_tut_ig3@', clip = 'machinic_loop_mechandplayer' }
local WAVE = { dict = 'oddjobs@towingcome_here', clip = 'come_here_idle_a' }
local THANKS = { dict = 'oddjobs@towing', clip = 'thanks_male_04' }
local TYRES = { wheel_lf = 0, wheel_rf = 1, wheel_lr = 4, wheel_rr = 5 }

local function isBike(veh) return GetVehicleClass(veh) == 8 end

-- Where the mechanic stands for a step, and what they look at. Third value: the door that covers the engine.
local function point(veh, step)
    local low, high = GetModelDimensions(GetEntityModel(veh))
    if step == 'plate' then return GetOffsetFromEntityInWorldCoords(veh, 0.0, low.y - 0.45, 0.0), GetOffsetFromEntityInWorldCoords(veh, 0.0, low.y, 0.0) end
    if isBike(veh) then
        local y = step == 'wheel_lf' and high.y * 0.6 or step == 'wheel_lr' and low.y * 0.6 or 0.0
        return GetOffsetFromEntityInWorldCoords(veh, low.x - 0.5, y, 0.0), GetOffsetFromEntityInWorldCoords(veh, 0.0, y, 0.0)
    end
    if step == 'bonnet' then
        local bone = GetEntityBoneIndexByName(veh, 'engine')
        local rear = bone ~= -1 and GetOffsetFromEntityGivenWorldCoords(veh, GetWorldPositionOfEntityBone(veh, bone)).y < -0.3
        local y = rear and low.y - 0.45 or high.y + 0.45
        return GetOffsetFromEntityInWorldCoords(veh, 0.0, y, 0.0), GetOffsetFromEntityInWorldCoords(veh, 0.0, rear and low.y or high.y, 0.0), rear and 5 or 4
    end
    local bone, left = GetEntityBoneIndexByName(veh, step), step:sub(7, 7) == 'l'
    local at = bone ~= -1 and GetOffsetFromEntityGivenWorldCoords(veh, GetWorldPositionOfEntityBone(veh, bone))
        or vector3(left and low.x or high.x, (step:sub(8, 8) == 'f' and high.y or low.y) * 0.6, 0.0)
    local x = left and low.x - 0.5 or high.x + 0.5
    return GetOffsetFromEntityInWorldCoords(veh, x, at.y, at.z), GetOffsetFromEntityInWorldCoords(veh, at.x, at.y, at.z)
end

M.point = point -- for client/ai.lua

local function rect(x, y, w, h, r, g, b, a) DrawRect(x, y, w, h, r, g, b, a) end

-- A marker runs over a bar; E has to be pressed while it is on the light part. Returns true for a hit, false for a miss, nil when stopped.
local function skillCheck(alive)
    local from = 0.45 + math.random() * 0.35
    local size, start = 0.13, GetGameTimer()
    while true do
        Wait(0)
        if not alive() then return nil end
        M.help('help_check')
        local at = (GetGameTimer() - start) / 1500
        if at > 1.0 then return false end
        local width, left = 0.16, 0.42
        rect(0.5, 0.86, width + 0.004, 0.026, 15, 17, 21, 220)
        rect(left + (from + size / 2) * width, 0.86, size * width, 0.018, 45, 212, 191, 255)
        rect(left + at * width, 0.86, 0.002, 0.030, 255, 255, 255, 255)
        if IsControlJustPressed(0, 38) or IsDisabledControlJustPressed(0, 38) then return at >= from and at <= from + size end
    end
end

local function progress(done)
    rect(0.5, 0.90, 0.164, 0.014, 15, 17, 21, 200)
    rect(0.42 + 0.08 * done, 0.90, 0.16 * done, 0.008, 245, 158, 11, 255)
end

M.progress = progress -- for client/toolbox.lua

-- One step of the work, from the E key to the server's answer.
local function doStep(id, veh, step)
    M.busy = true
    if M.request('stepStart', id) then
        local ped = PlayerPedId()
        local _, look, door = point(veh, step)
        local anim = step == 'bonnet' and ENGINE or WHEEL
        local opened = door and IsVehicleSeatFree(veh, -1) and GetVehicleDoorAngleRatio(veh, door) < 0.1 and M.control(veh)
        if opened then SetVehicleDoorOpen(veh, door, false, false) end
        TaskTurnPedToFaceCoord(ped, look.x, look.y, look.z, 700)
        Wait(700)
        if M.loadAnim(anim.dict) then TaskPlayAnim(ped, anim.dict, anim.clip, 4.0, -4.0, -1, 1, 0.0, false, false, false) end

        local stopped = false
        local function alive()
            DisableControlAction(0, 73, true)
            if run ~= id or IsEntityDead(ped) or IsPedRagdoll(ped) or not DoesEntityExist(veh) or IsDisabledControlJustPressed(0, 73)
                or #(GetEntityCoords(ped) - GetEntityCoords(veh)) > 6.0 then stopped = true end
            return not stopped
        end
        local total = Config.StepSeconds * 1000
        local start, finish = GetGameTimer(), GetGameTimer() + total
        local checks, n = {}, Config.SkillChecks
        for i = 1, n do checks[i] = start + math.floor(total * (i - 0.6) / n) end
        while GetGameTimer() < finish and alive() do
            Wait(0)
            M.help('help_working')
            progress(math.min(1.0, (GetGameTimer() - start) / (finish - start)))
            if checks[1] and GetGameTimer() >= checks[1] then
                table.remove(checks, 1)
                local hit = skillCheck(alive)
                if hit == false then
                    finish = finish + Config.MissSeconds * 1000
                    M.notify('check_missed', 'warn')
                end
            end
        end
        if not IsEntityDead(ped) then StopAnimTask(ped, anim.dict, anim.clip, 2.0) end
        if opened and DoesEntityExist(veh) and NetworkHasControlOfEntity(veh) then SetVehicleDoorShut(veh, door, false) end
        if stopped then
            Callback.await('stepStop')
            if run == id then M.notify('work_stopped', 'warn') end
        else
            M.request('stepDone', id)
        end
    end
    M.busy = false
end

---------------------------------------------------------------- the driver of a breakdown
local function loadModel(name)
    local model = joaat(name)
    if not IsModelInCdimage(model) then return end
    RequestModel(model)
    local limit = GetGameTimer() + 5000
    while not HasModelLoaded(model) and GetGameTimer() < limit do Wait(0) end
    return HasModelLoaded(model) and model or nil
end

local function removePed(ped)
    if ped and DoesEntityExist(ped) then
        SetEntityAsMissionEntity(ped, true, true)
        DeleteEntity(ped)
    end
end

-- Hands the driver back to the game: they walk away.
local function dismiss()
    local ped = customer
    customer = nil
    if not ped or not DoesEntityExist(ped) then return end
    ClearPedTasks(ped)
    SetBlockingOfNonTemporaryEvents(ped, false)
    TaskWanderStandard(ped, 10.0, 10)
    SetEntityAsNoLongerNeeded(ped)
end

local function spawnCustomer(id, veh)
    local model = loadModel(Config.Customers[math.random(#Config.Customers)])
    if not model or run ~= id or not DoesEntityExist(veh) then return end
    local _, high = GetModelDimensions(GetEntityModel(veh))
    local p = GetOffsetFromEntityInWorldCoords(veh, high.x + 1.8, -0.5, 0.0) -- the pavement side
    local found, z = GetGroundZFor_3dCoord(p.x, p.y, p.z + 1.0, false)
    local ped = CreatePed(4, model, p.x, p.y, found and z or p.z - 0.5, GetEntityHeading(veh) + 180.0, true, true)
    SetModelAsNoLongerNeeded(model)
    if not ped or ped == 0 then return end
    SetEntityAsMissionEntity(ped, true, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedCanBeDraggedOut(ped, false)
    if M.loadAnim(WAVE.dict) then TaskPlayAnim(ped, WAVE.dict, WAVE.clip, 4.0, -4.0, -1, 49, 0.0, false, false, false) end
    customer = ped
end

-- The repaired car: the driver says thanks, gets in and drives away. The server removes the car a little later.
RegisterNetEvent('rsg-mechanic:client:goodbye', function(net)
    local ped, veh = customer, M.vehicle(net)
    customer = nil
    if not ped or not DoesEntityExist(ped) then return end
    CreateThread(function()
        ClearPedTasks(ped)
        TaskTurnPedToFaceEntity(ped, PlayerPedId(), 1000)
        Wait(1000)
        if M.loadAnim(THANKS.dict) and DoesEntityExist(ped) then
            TaskPlayAnim(ped, THANKS.dict, THANKS.clip, 4.0, -4.0, 2500, 48, 0.0, false, false, false)
            Wait(2500)
        end
        if veh and DoesEntityExist(veh) and DoesEntityExist(ped) then
            TaskEnterVehicle(ped, veh, 20000, -1, 1.0, 1, 0)
            local limit = GetGameTimer() + 20000
            while DoesEntityExist(ped) and DoesEntityExist(veh) and not IsPedInVehicle(ped, veh, false) and GetGameTimer() < limit do Wait(250) end
            if DoesEntityExist(ped) and DoesEntityExist(veh) and IsPedInVehicle(ped, veh, false) then
                SetVehicleEngineOn(veh, true, false, false)
                TaskVehicleDriveWander(ped, veh, 14.0, 786603)
            end
        end
        local limit = GetGameTimer() + 45000
        while DoesEntityExist(ped) and GetGameTimer() < limit and #(GetEntityCoords(ped) - GetEntityCoords(PlayerPedId())) < 150.0 do Wait(1000) end
        removePed(ped)
    end)
end)

---------------------------------------------------------------- preparing the cars the server made
-- Both return true once it is done; that takes the ground around the car and control over it.
local function prepareRoad(veh, t)
    if not HasCollisionLoadedAroundEntity(veh) or not NetworkHasControlOfEntity(veh) then return false end
    SetVehicleOnGroundProperly(veh)
    SetVehicleDirtLevel(veh, 12.0)
    SetVehicleEngineOn(veh, false, true, true)
    if t.step == 1 then SetVehicleEngineHealth(veh, 350.0) end -- smokes
    for _, step in ipairs(t.steps) do
        if TYRES[step] then
            SetVehicleTyresCanBurst(veh, true)
            SetVehicleTyreBurst(veh, TYRES[step], true, 1000.0)
        end
    end
    local _, _, door = point(veh, 'bonnet')
    if door then SetVehicleDoorOpen(veh, door, false, true) end
    return true
end

local function prepareLift(veh, t)
    if not HasCollisionLoadedAroundEntity(veh) or not NetworkHasControlOfEntity(veh) then return false end
    if t.onLift then
        SetEntityCoordsNoOffset(veh, W.lift.x, W.lift.y, W.lift.z, false, false, false)
        SetEntityHeading(veh, W.lift.w)
    end
    SetVehicleOnGroundProperly(veh)
    if t.stage == 'work' then FreezeEntityPosition(veh, true) end
    SetVehicleEngineOn(veh, false, true, true)
    return true
end

---------------------------------------------------------------- a job
local function workLoop(id)
    local prepared, unfrozen, goal = false, false, nil
    while run == id do
        local t = M.state and M.state.task
        if not t or t.id ~= id then break end
        local wait, ped = 300, PlayerPedId()
        local mine = t.kind == 'call' or t.kind == 'plate' -- a player's car: nothing to prepare
        local pos, veh = GetEntityCoords(ped), M.vehicle(t.net)

        if veh and not prepared and #(GetEntityCoords(veh) - pos) < 120.0 then
            if mine then prepared = true
            else
                if not NetworkHasControlOfEntity(veh) then NetworkRequestControlOfEntity(veh) end
                prepared = (t.kind == 'road' and prepareRoad or prepareLift)(veh, t)
                if prepared and t.kind == 'road' and not customer then spawnCustomer(id, veh) end
            end
        end

        if t.stage == 'deliver' then
            M.status = 'stage_deliver'
            if veh and not unfrozen and M.control(veh) then
                FreezeEntityPosition(veh, false)
                unfrozen = true
            end
            local drop = Config.Drops[t.drop]
            if M.inside(pos) then
                M.goal(nil)
                M.status = 'stage_out'
            else
                M.goal('drop' .. id, drop)
                local driving = veh and GetPedInVehicleSeat(veh, -1) == ped
                if not driving then
                    M.status = 'stage_back_in'
                    if veh then
                        local p = GetEntityCoords(veh)
                        if #(p - pos) < 60.0 then wait = 0 M.marker(2, p + vector3(0.0, 0.0, 2.0), 0.6) end
                    end
                elseif #(vector2(pos.x, pos.y) - vector2(drop.x, drop.y)) < 80.0 then
                    wait = 0
                    M.marker(1, drop - vector3(0.0, 0.0, 0.9), 5.0)
                    if #(vector2(pos.x, pos.y) - vector2(drop.x, drop.y)) < Config.Lift.DropRadius then
                        if GetEntitySpeed(veh) < 0.8 then
                            if not M.request('deliver', id) then Wait(3000) end
                        else
                            M.help('help_stop')
                        end
                    end
                end
            end
        else
            local target = veh and GetEntityCoords(veh) or (t.spot and Config.Spots[t.spot]) or goal
            for _, c in ipairs(M.state.calls) do if c.mine then goal = vector3(c.x, c.y, c.z) if not veh then target = goal end end end
            if target and not (M.inside(vector3(target.x, target.y, target.z)) and not M.inside(pos)) then M.goal('car' .. id, target)
            elseif target then M.goal('shop' .. id, W.door) end -- the car is in the workshop
            M.status = 'stage_goto'
            if veh and not M.busy and #(GetEntityCoords(veh) - pos) < 15.0 then
                M.status = t.kind == 'plate' and 'stage_plate' or 'stage_work'
                local step = t.steps[t.step] or 'bonnet'
                if not IsPedInAnyVehicle(ped, false) and not IsEntityDead(ped) and (prepared or mine) then
                    wait = 0
                    local at = point(veh, step)
                    M.marker(2, at + vector3(0.0, 0.0, 0.5), 0.35)
                    if #(vector2(pos.x, pos.y) - vector2(at.x, at.y)) < Config.WorkDistance and math.abs(pos.z - at.z) < 2.0 then
                        M.help(step == 'bonnet' and 'help_engine' or step == 'plate' and 'help_plate' or 'help_wheel')
                        if IsControlJustPressed(0, 38) then doStep(id, veh, step) end
                    end
                end
            end
        end
        Wait(wait)
    end
end

-- Called by client/main.lua whenever the server sends the shift.
function M.taskChanged()
    local t = M.state and M.state.task
    local id = t and t.id or nil
    if id == running then return end
    running = id
    run = id or -1
    M.status = nil
    M.goal(nil)
    if not id then
        SetTimeout(500, function() if running == nil then dismiss() end end) -- a goodbye comes first when the job was done
        return
    end
    dismiss()
    CreateThread(function() workLoop(id) end)
end

-- The server asks the game that controls a car to repair it.
RegisterNetEvent('rsg-mechanic:client:fix', function(net)
    CreateThread(function()
        local veh = M.vehicle(net)
        if not veh or not M.control(veh) then return end
        SetVehicleFixed(veh)
        SetVehicleDeformationFixed(veh)
        for _, door in ipairs({ 4, 5 }) do SetVehicleDoorShut(veh, door, false) end
        SetVehicleUndriveable(veh, false)
        SetVehicleEngineHealth(veh, 1000.0)
        SetVehicleBodyHealth(veh, 1000.0)
        SetVehiclePetrolTankHealth(veh, 1000.0)
    end)
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then removePed(customer) end
end)
