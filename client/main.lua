-- The mechanic job: the workshop door, duty, the calls on the map and the panel. The other client files use the table M.
M = {
    player = GetResourceState('rsg-core') == 'started' and exports['rsg-core']:GetPlayerData() or nil,
    state = nil,   -- the shift as the server sees it, or nil
    call = nil,    -- this player's own call for a mechanic, or nil
    status = nil,  -- what the panel tells the mechanic to do, set by client/work.lua
    busy = false,  -- working on a car or going through the workshop door
}
local W = Config.Workshop
local blips, goalBlip, goalKey = {}, nil, nil
local zones = {}
local panelOn = false

AddEventHandler('rsg-core:client:dataChanged', function(data) M.player = data end)

function M.notify(key, kind) exports['rsg-core']:Notify({ description = L(key), type = kind, icon = 'car' }) end

function M.help(key, ...)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(L(key, ...))
    EndTextCommandDisplayHelp(0, false, true, -1)
end

function M.request(name, ...)
    local res = Callback.await(name, ...)
    if not res or not res.ok then M.notify(res and res.err or 'err_generic', 'error') return nil end
    return res
end

function M.vehicle(net)
    if net and NetworkDoesNetworkIdExist(net) then
        local veh = NetworkGetEntityFromNetworkId(net)
        if veh ~= 0 and DoesEntityExist(veh) then return veh end
    end
end

function M.control(ent)
    local limit = GetGameTimer() + 2000
    while DoesEntityExist(ent) and not NetworkHasControlOfEntity(ent) and GetGameTimer() < limit do
        NetworkRequestControlOfEntity(ent)
        Wait(50)
    end
    return DoesEntityExist(ent) and NetworkHasControlOfEntity(ent)
end

function M.loadAnim(dict)
    RequestAnimDict(dict)
    local limit = GetGameTimer() + 5000
    while not HasAnimDictLoaded(dict) and GetGameTimer() < limit do Wait(0) end
    return HasAnimDictLoaded(dict)
end

function M.inside(pos) return #((pos or GetEntityCoords(PlayerPedId())) - W.centre) <= W.insideRadius end

function M.marker(kind, pos, size)
    DrawMarker(kind, pos.x, pos.y, pos.z, 0.0, 0.0, 0.0, kind == 2 and 180.0 or 0.0, 0.0, 0.0, size, size, kind == 2 and size or 0.8, 245, 158, 11, 150,
        kind == 2, false, 2, false, nil, nil, false)
end

local function hired() return M.player ~= nil and type(M.player.jobs) == 'table' and M.player.jobs[Config.Job] ~= nil end
local function working() return M.player ~= nil and M.player.job ~= nil and M.player.job.name == Config.Job end

---------------------------------------------------------------- map
local function name(blip, text)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandSetBlipName(blip)
end

-- The one blip with a route. key tells the goals apart, so it is only made again when the goal changes.
function M.goal(key, pos)
    if key == goalKey then
        if goalBlip and pos and DoesBlipExist(goalBlip) then SetBlipCoords(goalBlip, pos.x, pos.y, pos.z) end
        return
    end
    if goalBlip and DoesBlipExist(goalBlip) then RemoveBlip(goalBlip) end
    goalKey, goalBlip = key, nil
    if not pos then return end
    goalBlip = AddBlipForCoord(pos.x, pos.y, pos.z)
    SetBlipSprite(goalBlip, 1)
    SetBlipColour(goalBlip, 5)
    SetBlipScale(goalBlip, 0.9)
    SetBlipRoute(goalBlip, true)
    SetBlipRouteColour(goalBlip, 5)
    name(goalBlip, L('blip_job'))
end

-- Calls that nobody has taken yet.
local function drawCalls()
    local keep = {}
    for _, c in ipairs(M.state and M.state.calls or {}) do
        if not c.mine then
            keep[c.id] = true
            local b = blips[c.id]
            if not b or not DoesBlipExist(b) then
                b = AddBlipForCoord(c.x, c.y, c.z)
                blips[c.id] = b
                SetBlipSprite(b, 446)
                SetBlipColour(b, 17)
                name(b, L('blip_call'))
            end
            SetBlipCoords(b, c.x, c.y, c.z)
        end
    end
    for id, b in pairs(blips) do
        if not keep[id] then
            if DoesBlipExist(b) then RemoveBlip(b) end
            blips[id] = nil
        end
    end
end

---------------------------------------------------------------- panel
local function openCall()
    for _, c in ipairs(M.state and M.state.calls or {}) do if not c.mine then return c end end
end

local function far(m) return m >= 1000 and ('%.1f km'):format(m / 1000) or ('%d m'):format(math.floor(m / 10 + 0.5) * 10) end
M.far = far

local function street(p)
    local text = GetStreetNameFromHashKey((GetStreetNameAtCoord(p.x, p.y, p.z)))
    return text ~= '' and text ~= 'NULL' and text or '-'
end

function M.carName(model)
    local label = GetLabelText(GetDisplayNameFromVehicleModel(type(model) == 'string' and joaat(model) or model))
    return label ~= 'NULL' and label or L('car')
end

local function gap(p) return #(GetEntityCoords(PlayerPedId()) - vector3(p.x, p.y, p.z)) end

function M.panel()
    local d
    if IsPauseMenuActive() then d = nil
    elseif M.state then
        local t, open = M.state.task, openCall()
        d = { title = L('panel_title'), rows = {} }
        if t then
            d.status = L(M.status or 'stage_goto')
            if t.customer then d.rows[#d.rows + 1] = { L('panel_customer'), t.customer } end
            local veh = M.vehicle(t.net)
            local model = t.model or (veh and GetEntityModel(veh))
            if model then d.rows[#d.rows + 1] = { L('panel_car'), M.carName(model) } end
            if t.text then d.rows[#d.rows + 1] = { L('panel_plate'), t.text } end
            if t.stage == 'work' and #t.steps > 0 then d.rows[#d.rows + 1] = { L('panel_step'), ('%d / %d'):format(t.step, #t.steps) } end
            d.rows[#d.rows + 1] = { L('panel_pay'), '$' .. t.pay }
            if (t.careful or 0) > 0 then d.rows[#d.rows + 1] = { L('panel_careful'), '+$' .. t.careful } end
        else
            d.status = L(open and 'duty_open' or 'duty_wait')
        end
        if open and (not t or t.kind == 'road') then
            d.rows[#d.rows + 1] = { L('panel_call'), ('%s, %s'):format(street(open), far(gap(open))) }
            d.hint = L('hint_accept', Config.AcceptKey)
        end
        d.foot = { { L('panel_done'), tostring(M.state.done) }, { L('panel_total'), '$' .. M.state.total } }
    elseif M.call then
        local c = M.call
        d = { title = L('panel_customer_title'), rows = {}, status = L(c.working and 'call_working' or c.state ~= 'open' and 'call_taken' or 'call_open') }
        if c.mechanic then d.rows[1] = { L('panel_mechanic'), c.mechanic } end
        local dist = c.dist or M.aiDist
        if dist and not c.working then d.rows[#d.rows + 1] = { L('panel_distance'), far(dist) } end
        d.rows[#d.rows + 1] = { L('panel_price'), '$' .. c.price }
    end
    if d then
        d.action, d.position = 'panel', Config.PanelPosition
        SendNUIMessage(d)
    elseif panelOn then
        SendNUIMessage({ action = 'hide' })
    end
    panelOn = d ~= nil
end

CreateThread(function()
    while true do
        Wait(500)
        if M.state or M.call or panelOn then M.panel() end
    end
end)

---------------------------------------------------------------- server messages
RegisterNetEvent('rsg-mechanic:client:duty', function(new)
    local van = M.state and M.vehicle(M.state.van)
    M.state = new
    if not new and van and IsPedInVehicle(PlayerPedId(), van, false) then TaskLeaveVehicle(PlayerPedId(), van, 0) end
    drawCalls()
    M.taskChanged()
    M.panel()
end)

RegisterNetEvent('rsg-mechanic:client:call', function(new)
    M.call = new
    if not new or new.state ~= 'ai' then M.stopAi() end
    M.callChanged()
    M.panel()
end)

---------------------------------------------------------------- engine
-- Cars made by the server do not always start by themselves: this starts the service vehicle and the workshop car.
CreateThread(function()
    local tries = 0
    while true do
        local wait, veh = 500, nil
        if M.state then
            local ped = PlayerPedId()
            local t = M.state.task
            for _, net in pairs({ M.state.van or -1, t and t.stage == 'deliver' and t.net or -1 }) do
                local v = M.vehicle(net)
                if v and GetPedInVehicleSeat(v, -1) == ped then veh = v end
            end
        end
        if veh then
            wait = 200
            if GetIsVehicleEngineRunning(veh) then
                tries = 15 -- started; from now on the driver may switch it off
            elseif tries < 15 or IsControlPressed(0, 71) then -- 71: accelerate
                tries = tries + 1
                local fuel = tonumber(Entity(veh).state.fuel)
                if not (fuel and fuel <= 0) and GetVehicleEngineHealth(veh) > 0 then
                    SetVehicleNeedsToBeHotwired(veh, false)
                    SetVehicleUndriveable(veh, false)
                    SetVehicleEngineOn(veh, true, false, false)
                end
            end
        else
            tries = 0
        end
        Wait(wait)
    end
end)

---------------------------------------------------------------- the door
local function hire() M.request('hire') end
local function startDuty() M.request('start') end
local function endDuty() M.request('stop') end
local function newVehicle() M.request('vehicle') end
-- Mechanics on duty and their customers; the AI mechanic works where the car stands.
function M.mayEnter() return M.state ~= nil or (M.call ~= nil and M.call.state ~= 'ai') end
local mayEnter = M.mayEnter

local function useTarget() return Config.UseTarget and GetResourceState('rsg-target') == 'started' end

local function removeZones()
    if GetResourceState('rsg-target') == 'started' then
        if #zones > 0 then exports['rsg-target']:removeGlobalVehicle('mechanic_plate') end
        for _, z in ipairs(zones) do exports['rsg-target']:removeZone(z) end
    end
    zones = {}
end

local function registerTarget()
    if not useTarget() then return end
    removeZones()
    local dist = Config.DoorDistance
    zones[1] = exports['rsg-target']:addSphereZone({ coords = W.door, radius = 1.5, name = 'rsg-mechanic:door', options = {
        { name = 'mechanic_hire', label = L('target_hire'), icon = 'fa-solid fa-briefcase', distance = dist, canInteract = function() return Config.OpenHiring and not hired() end, onSelect = hire },
        { name = 'mechanic_start', label = L('target_start'), icon = 'fa-solid fa-wrench', distance = dist, canInteract = function() return hired() and not M.state end, onSelect = startDuty },
        { name = 'mechanic_enter', label = L('target_enter'), icon = 'fa-solid fa-door-open', distance = dist, canInteract = mayEnter, onSelect = function() M.enter() end },
        { name = 'mechanic_vehicle', label = L('target_vehicle'), icon = 'fa-solid fa-truck', distance = dist, canInteract = function() return M.state ~= nil end, onSelect = newVehicle },
        { name = 'mechanic_stop', label = L('target_stop'), icon = 'fa-solid fa-flag-checkered', distance = dist, canInteract = function() return M.state ~= nil end, onSelect = endDuty },
    } })
    if Config.Plates.Enabled then
        exports['rsg-target']:addGlobalVehicle({ { name = 'mechanic_plate', label = L('target_plate'), icon = 'fa-solid fa-id-card', distance = 3.0,
            canInteract = M.canPlate, onSelect = function(d) M.makePlate(d.entity) end } })
    end
end
AddEventHandler('onClientResourceStart', function(res) if res == 'rsg-target' then zones = {} registerTarget() end end)

CreateThread(function()
    if Config.Blip then
        local b = AddBlipForCoord(W.door.x, W.door.y, W.door.z)
        SetBlipSprite(b, Config.Blip.sprite)
        SetBlipColour(b, Config.Blip.colour)
        SetBlipScale(b, Config.Blip.scale)
        SetBlipAsShortRange(b, true)
        name(b, L('blip_workshop'))
    end
    local tries = 0
    while Config.UseTarget and GetResourceState('rsg-target') ~= 'started' and tries < 100 do Wait(100) tries = tries + 1 end
    if #zones == 0 then registerTarget() end
    while true do
        local wait, ped = 1000, PlayerPedId()
        if not useTarget() and not IsEntityDead(ped) and not IsPedInAnyVehicle(ped, false) and not M.busy then
            local away = #(GetEntityCoords(ped) - W.door)
            if away < 20.0 then
                wait = 0
                M.marker(1, W.door - vector3(0.0, 0.0, 1.0), 1.2)
                if away < Config.DoorDistance then
                    M.help(M.state and 'prompt_on_duty' or mayEnter() and 'prompt_enter' or working() and 'prompt_start' or hired() and 'err_switch' or 'prompt_hire')
                    if IsControlJustPressed(0, 38) then
                        if mayEnter() then M.enter() elseif hired() then startDuty() else hire() end
                    end
                end
            end
        end
        Wait(wait)
    end
end)

---------------------------------------------------------------- commands
if Config.Command then
    RegisterCommand(Config.Command, function() if M.state then endDuty() else startDuty() end end, false)
end
RegisterCommand(Config.AcceptCommand, function()
    if not M.state or IsNuiFocused() or IsEntityDead(PlayerPedId()) or (M.state.task and M.state.task.kind ~= 'road') or LocalPlayer.state.gizmoActive then return end
    local c = openCall()
    if c then M.request('accept', c.id) end
end, false)
RegisterKeyMapping(Config.AcceptCommand, L('key_accept'), 'keyboard', Config.AcceptKey)
if Config.DropCommand then
    RegisterCommand(Config.DropCommand, function() if M.state then M.request('drop') end end, false)
end

exports('IsOnDuty', function() return M.state ~= nil end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for _, b in pairs(blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    if goalBlip and DoesBlipExist(goalBlip) then RemoveBlip(goalBlip) end
    removeZones()
end)
