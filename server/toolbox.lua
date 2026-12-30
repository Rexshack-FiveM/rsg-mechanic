-- The toolbox: an item with which players repair their own vehicle. The server finds the car, checks who owns it, times the work
-- and takes a use off the toolbox. How full a toolbox is, is kept as its durability: 100 is a new one.
local T, S = Config.Toolbox, Server
local core, inv = exports['rsg-core'], exports['rsg-inventory']
local repairs = {} -- [src] = the repair somebody is doing now

local function damaged(veh)
    local miss, tyres = S.damageOf(veh)
    return miss >= 0.01 or #tyres > 0 or (tonumber(Entity(veh).state.rsg_steerpull) or 0) ~= 0 -- the bent steering of rsg-vehicledamage
end

-- What stops this player from working at all, or nil.
local function blocked(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or core:IsDead(src) ~= false or S.held(src) or GetVehiclePedIsIn(ped, false) ~= 0 then return 'err_generic' end
end

local function near(src, veh)
    return GetEntityRoutingBucket(veh) == GetPlayerRoutingBucket(src) and #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(veh)) <= T.Distance
end

-- What stops this car from being repaired now, or nil.
local function carBlocked(veh)
    if GetVehicleEngineHealth(veh) <= -3900.0 then return 'err_vehicle' end -- burnt out
    if not damaged(veh) then return 'err_undamaged' end
    if #(GetEntityVelocity(veh)) > 1.0 then return 'err_moving' end
    if GetPedInVehicleSeat(veh, -1) ~= 0 then return 'err_toolbox_driver' end
    for _, c in pairs(S.calls) do if c.veh == veh then return 'err_called' end end
end

-- The dealership knows the owner. The state rsg_owner only helps to find the car: a player's game could change it.
local function owns(src, veh)
    if GetResourceState('rsg-dealership') ~= 'started' then return false end
    local ok, car = pcall(function() return exports['rsg-dealership']:GetSpawnedCar(NetworkGetNetworkIdFromEntity(veh)) end)
    local cid = core:GetCitizenId(src)
    return ok and type(car) == 'table' and cid ~= nil and car.owner == cid
end

-- The nearest car of this player, a damaged one first.
local function findCar(src)
    local pos, cid, best, bestGap = GetEntityCoords(GetPlayerPed(src)), core:GetCitizenId(src), nil, nil
    for _, veh in ipairs(GetAllVehicles()) do
        if cid and near(src, veh) and Entity(veh).state.rsg_owner == cid then
            local gap = #(GetEntityCoords(veh) - pos) + (damaged(veh) and 0.0 or 1000.0)
            if not best or gap < bestGap then best, bestGap = veh, gap end
        end
    end
    return best
end

-- The toolbox that was used, or another one when that was put away meanwhile.
local function findBox(src, slot)
    local it = inv:GetSlot(src, slot)
    if it and it.name == T.Item then return slot, it end
    slot = (inv:GetSlotsWithItem(src, T.Item) or {})[1]
    it = slot and inv:GetSlot(src, slot)
    if it and it.name == T.Item then return slot, it end
end

-- Takes one use. Returns how many are left, or nil when there is no toolbox.
local function takeUse(src, wanted)
    local slot, it = findBox(src, wanted)
    if not slot then return nil end
    local meta = it.metadata or {}
    local left = math.floor((tonumber(meta.durability) or 100) * T.Uses / 100 + 0.5) - 1
    if left <= 0 then return inv:RemoveItem(src, T.Item, 1, nil, slot) and 0 or nil end
    meta.durability = left * 100 / T.Uses
    return inv:SetMetadata(src, slot, meta) and left or nil
end

-- rsg-inventory calls this when the item is used. It is a server event, so players cannot send it.
AddEventHandler('rsg-mechanic:server:toolbox', function(src, item)
    if not T.Enabled or type(item) ~= 'table' or item.name ~= T.Item then return end
    local now = GetGameTimer()
    if repairs[src] and now - repairs[src].ms < (T.Seconds + 5) * 1000 then return end -- still at it
    repairs[src] = nil
    local err = blocked(src)
    if err then return S.notify(src, err, 'error') end
    local veh = findCar(src)
    if not veh then return S.notify(src, 'err_toolbox_car', 'error') end
    err = carBlocked(veh)
    if err then return S.notify(src, err, 'error') end
    local r = { veh = veh, slot = item.slot, ms = now }
    repairs[src] = r
    if not owns(src, veh) then -- waits for the database
        if repairs[src] == r then repairs[src] = nil end
        return S.notify(src, 'err_toolbox_car', 'error')
    end
    if repairs[src] ~= r then return end -- the player left meanwhile
    r.ms = GetGameTimer()
    TriggerClientEvent('rsg-mechanic:client:toolbox', src, NetworkGetNetworkIdFromEntity(veh))
end)

S.guarded('toolboxStop', function(src)
    repairs[src] = nil
    return { ok = true }
end)

S.guarded('toolboxDone', function(src)
    local r = repairs[src]
    repairs[src] = nil
    if not r or GetGameTimer() - r.ms < T.Seconds * 1000 - 500 then return S.fail('err_generic') end
    if not DoesEntityExist(r.veh) or not owns(src, r.veh) or not DoesEntityExist(r.veh) then return S.fail('err_toolbox_car') end
    -- owns() waits, so everything else is checked after it.
    local err = blocked(src) or (not near(src, r.veh) and 'err_car_far') or carBlocked(r.veh)
    if err then return S.fail(err) end
    local left = takeUse(src, r.slot)
    if not left then return S.fail('err_toolbox_none') end
    S.fixCar(r.veh)
    if left > 0 then S.notify(src, 'toolbox_fixed', 'success', nil, left) else S.notify(src, 'toolbox_last', 'success') end
    S.log(Config.LogToolbox, 'toolbox', { src = src, title = 'Car repaired with a toolbox', level = 'info', fields = {
        { name = 'Plate', value = GetVehicleNumberPlateText(r.veh) or '-' }, { name = 'Uses left', value = tostring(left) } } })
    return { ok = true }
end)

AddEventHandler('rsg-core:server:playerUnloaded', function(src) repairs[src] = nil end)
AddEventHandler('playerDropped', function() repairs[source] = nil end)

---------------------------------------------------------------- the item
-- Adds the item when it is missing, and gives an existing one that does nothing yet its use. Anything else stays as the owner set it.
local function setItem()
    local ok, have = pcall(function() return inv:Items() end)
    if not ok or type(have) ~= 'table' or not next(have) then return false end
    local old = have[T.Item]
    if old and old.use then return true end
    local new = {}
    for k, v in pairs(old or T.Definition) do new[k] = v end
    new.stack = 1 -- every toolbox has its own number of uses
    new.close = true
    new.use = { consume = 0, serverEvent = 'rsg-mechanic:server:toolbox' }
    local added, err = inv:AddItemDefinition(T.Item, new)
    if not added then print(('^1[rsg-mechanic] item %s was not saved: %s^0'):format(T.Item, tostring(err))) end
    return true
end

local function setup()
    for _ = 1, 60 do
        if GetResourceState('rsg-inventory') == 'started' and setItem() then return end
        Wait(1000)
    end
    print('^3[rsg-mechanic] rsg-inventory is not running: the toolbox was not added^0')
end
AddEventHandler('onResourceStart', function(res)
    if T.Enabled and (res == GetCurrentResourceName() or res == 'rsg-inventory') then CreateThread(setup) end
end)
