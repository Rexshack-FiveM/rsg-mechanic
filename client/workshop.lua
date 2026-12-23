-- In and out of the workshop, taking a workshop car, and the ride back after a delivery.
local W = Config.Workshop
local ready = false
local rideUntil = 0

-- The interior comes from rsg-ipl. It switches on three versions of the car lift at once; one is enough.
local function prepareInterior()
    local id = GetInteriorAtCoords(W.interior.x, W.interior.y, W.interior.z)
    if id == 0 or not IsValidInterior(id) then return false end
    if not ready then
        ready = true
        for _, set in ipairs({ 'entity_set_car_lift_cutscene', 'entity_set_car_lift_purchase' }) do
            if IsInteriorEntitySetActive(id, set) then DeactivateInteriorEntitySet(id, set) end
        end
        if not IsInteriorEntitySetActive(id, 'entity_set_car_lift_default') then ActivateInteriorEntitySet(id, 'entity_set_car_lift_default') end
        RefreshInterior(id)
    end
    return true, id
end

local function fade(out)
    if out then
        DoScreenFadeOut(400)
        local limit = GetGameTimer() + 2000
        while not IsScreenFadedOut() and GetGameTimer() < limit do Wait(0) end
    else
        DoScreenFadeIn(500)
    end
end

-- Puts the player, or the car they drive, somewhere and waits until the ground is there.
local function move(pos)
    local ped = PlayerPedId()
    local veh = GetVehiclePedIsIn(ped, false)
    local ent = veh ~= 0 and veh or ped
    RequestCollisionAtCoord(pos.x, pos.y, pos.z)
    FreezeEntityPosition(ent, true)
    if veh ~= 0 then SetPedCoordsKeepVehicle(ped, pos.x, pos.y, pos.z + 0.5) else SetEntityCoords(ped, pos.x, pos.y, pos.z, false, false, false, false) end
    SetEntityHeading(ent, pos.w)
    local limit = GetGameTimer() + 8000
    while not HasCollisionLoadedAroundEntity(ent) and GetGameTimer() < limit do
        RequestCollisionAtCoord(pos.x, pos.y, pos.z)
        Wait(50)
    end
    local id = GetInteriorAtCoords(pos.x, pos.y, pos.z)
    while id ~= 0 and not IsInteriorReady(id) and GetGameTimer() < limit do Wait(50) end
    FreezeEntityPosition(ent, false)
    if veh ~= 0 then SetVehicleOnGroundProperly(veh) end
    SetGameplayCamRelativeHeading(0.0)
end

local function go(name)
    if M.busy then return end
    M.busy = true
    fade(true)
    local res = M.request(name)
    if res then move(res.pos) end
    fade(false)
    M.busy = false
    return res ~= nil
end

function M.enter()
    if M.busy then return end
    local ped = PlayerPedId()
    local veh = GetVehiclePedIsIn(ped, false)
    if veh ~= 0 then
        local low, high = GetModelDimensions(GetEntityModel(veh))
        if high.y - low.y > W.maxLength then return M.notify('err_too_big', 'error') end
    end
    if not prepareInterior() then return M.notify('err_interior', 'error') end
    go('enter')
end

-- Somebody else drives: only the screen has to follow.
RegisterNetEvent('rsg-mechanic:client:passenger', function()
    CreateThread(function()
        prepareInterior()
        fade(true)
        Wait(2500)
        fade(false)
    end)
end)

RegisterNetEvent('rsg-mechanic:client:ride', function(seconds) rideUntil = GetGameTimer() + seconds * 1000 end)

local function driving(ped)
    local veh = GetVehiclePedIsIn(ped, false)
    return veh ~= 0 and GetPedInVehicleSeat(veh, -1) == ped
end

CreateThread(function()
    while true do
        local wait, ped = 800, PlayerPedId()
        local pos = GetEntityCoords(ped)
        if not M.busy and not IsEntityDead(ped) then
            local car = IsPedInAnyVehicle(ped, false)
            if M.inside(pos) then
                wait = 0
                local away = #(pos - W.exit)
                M.marker(1, W.exit - vector3(0.0, 0.0, 0.1), 2.0)
                if away < (car and 6.0 or 2.0) and (not car or driving(ped)) then
                    M.help('help_exit')
                    if IsControlJustPressed(0, 38) then go('exit') end
                elseif M.state and Config.Lift.Enabled and not car and (not M.state.task or M.state.task.kind == 'road') then
                    M.marker(2, W.board + vector3(0.0, 0.0, 1.0), 0.4)
                    if #(pos - W.board) < 1.8 then
                        M.help('help_lift')
                        if IsControlJustPressed(0, 38) then M.request('lift') Wait(500) end
                    end
                end
            elseif (M.state or M.call) and car and #(pos - W.garage) < 25.0 and driving(ped) then
                wait = 0
                M.marker(1, W.garage - vector3(0.0, 0.0, 0.9), 3.0)
                if #(pos - W.garage) < W.garageDistance and GetEntitySpeed(ped) < 3.0 then
                    M.help('help_enter')
                    if IsControlJustPressed(0, 38) then M.enter() end
                end
            elseif rideUntil > GetGameTimer() and M.state then
                wait = 0
                if car then M.help('help_ride_out')
                else
                    M.help('help_ride')
                    if IsControlJustPressed(0, 38) then
                        rideUntil = 0
                        go('ride')
                    end
                end
            end
        end
        Wait(wait)
    end
end)
