-- Custom number plates: the window of the mechanic to write one, and the window of the owner who is asked.
local W = Config.Workshop
local page = nil  -- 'make' or 'offer' while a window is open
local offer = nil -- what the server asks this player, or nil
local GENERIC = { ok = false, err = 'err_generic' }

-- For the target option on cars. The server checks everything again.
function M.canPlate(veh)
    if not M.state or M.busy or (M.state.task and M.state.task.kind ~= 'road') or not Entity(veh).state.rsg_owner then return false end
    local pos = GetEntityCoords(veh)
    return M.inside(pos) or #(pos - W.garage) <= W.radius
end

local function close()
    if not page then return end
    page = nil
    SetNuiFocusKeepInput(false)
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'closePlate' })
end

local function show(name, data)
    page = name
    data.car = M.carName(data.model)
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(true)
    SendNUIMessage({ action = 'openPlate', page = name, labels = LocaleTable(), data = data })
    CreateThread(function()
        while page == name do
            DisableAllControlActions(0)
            EnableControlAction(0, 249, true) -- push to talk
            if IsEntityDead(PlayerPedId()) then close() end
            Wait(0)
        end
    end)
end

local function free() return not page and not IsNuiFocused() and not IsPauseMenuActive() and not IsEntityDead(PlayerPedId()) end

function M.makePlate(veh)
    if not free() or not DoesEntityExist(veh) or not NetworkGetEntityIsNetworked(veh) then return end
    CreateThread(function()
        local net = NetworkGetNetworkIdFromEntity(veh)
        local res = M.request('plateInfo', net)
        if not res or not free() then return end
        res.net = net
        show('make', res)
    end)
end

if Config.Plates.Enabled and Config.Plates.Command then
    RegisterCommand(Config.Plates.Command, function()
        if not M.state then return M.notify('err_not_on_duty', 'error') end
        local pos, best, gap = GetEntityCoords(PlayerPedId()), nil, Config.Plates.Distance
        for _, veh in ipairs(GetGamePool('CVehicle')) do
            local d = #(GetEntityCoords(veh) - pos)
            if d < gap and Entity(veh).state.rsg_owner then best, gap = veh, d end
        end
        if not best then return M.notify('err_plate_car', 'error') end
        M.makePlate(best)
    end, false)
end

-- The owner is asked. The window waits until no other page is open. nil: the question is gone.
RegisterNetEvent('rsg-mechanic:client:plateOffer', function(new)
    offer = new
    if not new then
        if page == 'offer' then close() end
        return
    end
    CreateThread(function()
        while offer == new and not free() do Wait(250) end
        if offer == new then show('offer', new) end
    end)
end)

RegisterNUICallback('plateClose', function(_, cb)
    cb({ ok = true })
    if page == 'offer' and offer then -- closing the window is a no
        local id = offer.id
        offer = nil
        close()
        Callback.await('plateAnswer', id, false)
    else
        close()
    end
end)
-- While a text box has the cursor the game gets no keys.
RegisterNUICallback('plateTyping', function(data, cb)
    cb({})
    if page then SetNuiFocusKeepInput(not (type(data) == 'table' and data.on == true)) end
end)
RegisterNUICallback('plateOrder', function(data, cb)
    if page ~= 'make' or type(data) ~= 'table' then return cb(GENERIC) end
    local res = Callback.await('plateOrder', data.net, data.text, data.price) or GENERIC
    cb(res)
    if not res.ok then return end
    close()
    if res.asked then M.notify('plate_asked', 'info') end
end)
RegisterNUICallback('plateAnswer', function(_, cb)
    if page ~= 'offer' or not offer then return cb(GENERIC) end
    local res = Callback.await('plateAnswer', offer.id, true) or GENERIC
    cb({ ok = true })
    offer = nil
    close()
    if not res.ok then M.notify(res.err, 'error') else M.notify('plate_yes', 'success') end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and page then
        SetNuiFocusKeepInput(false)
        SetNuiFocus(false, false)
    end
end)
