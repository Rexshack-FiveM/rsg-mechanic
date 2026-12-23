-- The window to call a mechanic. The phone opens it with exports['rsg-mechanic']:Open().
local isOpen = false

local function holdControls()
    CreateThread(function()
        while isOpen do
            DisableAllControlActions(0)
            EnableControlAction(0, 249, true) -- push to talk
            Wait(0)
        end
    end)
end

local function info()
    local res = Callback.await('info') or { ok = false, err = 'err_generic' }
    if res.car then res.car.name = M.carName(res.car.model) end
    return res
end

local function close()
    if not isOpen then return end
    isOpen = false
    SetNuiFocusKeepInput(false)
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'closeApp' })
end

local function open()
    if isOpen or IsPauseMenuActive() or IsEntityDead(PlayerPedId()) then return end
    local data = info()
    if not data.ok then return M.notify(data.err or 'err_generic', 'error') end
    isOpen = true
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(true)
    holdControls()
    SendNUIMessage({ action = 'openApp', labels = LocaleTable(), info = data })
end

function M.callChanged()
    if isOpen then CreateThread(function() SendNUIMessage({ action = 'info', info = info() }) end) end
end

RegisterNUICallback('close', function(_, cb) close() cb({ ok = true }) end)
RegisterNUICallback('info', function(_, cb) cb(info()) end)
RegisterNUICallback('call', function(data, cb)
    cb(type(data) == 'table' and Callback.await('call', data.net, data.price) or { ok = false, err = 'err_generic' })
end)
RegisterNUICallback('cancel', function(_, cb) cb(Callback.await('cancelCall') or { ok = false, err = 'err_generic' }) end)

CreateThread(function() -- somebody who goes down cannot hold a phone
    while true do
        Wait(500)
        if isOpen and IsEntityDead(PlayerPedId()) then close() end
    end
end)

exports('Open', open)
exports('Close', close)
if Config.CallCommand then RegisterCommand(Config.CallCommand, function() if isOpen then close() else open() end end, false) end

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and isOpen then
        SetNuiFocusKeepInput(false)
        SetNuiFocus(false, false)
    end
end)
