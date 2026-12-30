-- The mechanic job. The server owns the calls, the jobs and the cars it makes. It sets every price, times every step of the work,
-- takes the customer's money and pays the mechanic. The clients show it and play the animations.
local core = exports['rsg-core']
local W = Config.Workshop
local duty = {}   -- [src] = the mechanic's shift
local calls = {}  -- [src of the customer] = the call
local busy, startedAt, vehicleAt, calledAt, liftAt, rides, plateAt = {}, {}, {}, {}, {}, {}, {} -- cleared on logout: Enhanced reuses server IDs
local helped = {} -- [mechanic citizenid .. customer citizenid] = os.time() of the last repair that gave reputation
local offers = {} -- [src of the owner] = a number plate they are asked about
local nextId = 0

local WHEELS = { { name = 'wheel_lf', id = 0 }, { name = 'wheel_rf', id = 1 }, { name = 'wheel_lr', id = 4 }, { name = 'wheel_rr', id = 5 } }

local function fail(err) return { ok = false, err = err } end
local function notify(src, key, kind, icon, ...) core:Notify(src, { description = L(key, ...), type = kind, icon = icon or 'car' }) end
local function log(on, event, data) if on then core:Log('mechanic', event, data) end end
local function xyz(v) return vector3(v.x, v.y, v.z) end
local function flat(a, b) return #(vector2(a.x, a.y) - vector2(b.x, b.y)) end
local function exists(ent) return ent ~= nil and ent ~= 0 and DoesEntityExist(ent) end
local function remove(ent) if exists(ent) then DeleteEntity(ent) end end

local function posOf(src)
    local ped = GetPlayerPed(src)
    if ped and ped ~= 0 then return GetEntityCoords(ped) end
end

local function atDoor(src)
    local pos = posOf(src)
    return pos ~= nil and #(pos - W.door) <= Config.DoorDistance + 3.0
end

local function inside(pos) return pos ~= nil and #(pos - W.centre) <= W.insideRadius end
local function atWorkshop(pos) return inside(pos) or (pos ~= nil and #(pos - W.garage) <= W.radius) end

local function working(src)
    local job = core:GetJob(src)
    return type(job) == 'table' and job.name == Config.Job
end

-- A mechanic who can work: on duty, still working the job and not down.
local function available(src) return duty[src] ~= nil and core:IsDead(src) == false and working(src) end

local function countFor(customer)
    local n = 0
    for src in pairs(duty) do if src ~= customer and available(src) then n = n + 1 end end
    return n
end

local function nameOf(src)
    local d = core:GetPlayerData(src)
    local ci = d and d.charinfo or {}
    local name = ('%s %s'):format(ci.firstname or '', ci.lastname or ''):gsub('^%s+', ''):gsub('%s+$', '')
    return name ~= '' and name or L('mechanic')
end

-- In cuffs or in jail: going into the workshop would take them away from the police.
local function held(src)
    if GetResourceState('rsg-police') ~= 'started' then return false end
    local ok, yes = pcall(function() return exports['rsg-police']:IsCuffed(src) or exports['rsg-police']:IsJailed(src) end)
    return ok and yes == true
end

local function flag(src, name, details, weight)
    if GetResourceState('rsg-anticheat') == 'started' then exports['rsg-anticheat']:Flag(src, name, details, weight) end
end
local function grace(src)
    if GetResourceState('rsg-anticheat') == 'started' then exports['rsg-anticheat']:Grace(src, 15) end
end

-- Honest work: reputation through rsg-reputation when it runs. In its own thread, so the job never waits for it.
local function addReputation(src, kind)
    local rep = Config.Reputation
    local points = rep and rep[kind] or 0
    Employment.Work(src, Config.Job, points) -- counts for the weekly job report of rsg-jobcentre
    if points <= 0 or GetResourceState('rsg-reputation') ~= 'started' then return end
    CreateThread(function()
        local ok, err = pcall(function() exports['rsg-reputation']:Add(src, rep.track, points, 'job_mechanic') end)
        if not ok then print(('^1[rsg-mechanic] reputation failed: %s^0'):format(err)) end
    end)
end

-- Two friends cannot collect reputation by breaking and repairing the same car.
local function mayRepute(src, customer)
    local now, keep = os.time(), Config.SameCustomerMinutes * 60
    for k, at in pairs(helped) do if now - at >= keep then helped[k] = nil end end
    local key = ('%s|%s'):format(core:GetCitizenId(src), core:GetCitizenId(customer))
    if helped[key] then return false end
    helped[key] = now
    return true
end

---------------------------------------------------------------- telling the players
local function sendDuty(src)
    local s = duty[src]
    if not s then return end
    local list = {}
    for customer, c in pairs(calls) do
        if customer ~= src and (c.state == 'open' or c.mechanic == src) and exists(c.veh) then
            local p = GetEntityCoords(c.veh)
            list[#list + 1] = { id = c.id, x = p.x, y = p.y, z = p.z, mine = c.mechanic == src }
        end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    local t = s.task
    TriggerClientEvent('rsg-mechanic:client:duty', src, { calls = list, done = s.done, total = s.total, van = s.net, task = t and {
        id = t.id, kind = t.kind, net = t.net, spot = t.spot, drop = t.drop, steps = t.steps, step = t.step, stage = t.stage,
        pay = t.pay, careful = t.careful, customer = t.customerName, model = t.model, text = t.text, onLift = t.onLift,
    } or nil })
end
local function sendAll() for src in pairs(duty) do sendDuty(src) end end

local function sendCustomer(src, c)
    TriggerClientEvent('rsg-mechanic:client:call', src, c and { state = c.state, mechanic = c.mechanicName, dist = c.dist, price = c.quote, working = c.begun } or nil)
end

---------------------------------------------------------------- damage and prices
local function burstTyres(veh)
    local out = {}
    for _, w in ipairs(WHEELS) do if IsVehicleTyreBurst(veh, w.id, false) then out[#out + 1] = w.name end end
    return out
end

-- How damaged a car is, from 0 to 1, and its burst tyres.
local function damageOf(veh)
    local function miss(v) return 1000.0 - math.max(0.0, math.min(1000.0, v or 1000.0)) end
    return (miss(GetVehicleEngineHealth(veh)) + miss(GetVehicleBodyHealth(veh)) + miss(GetVehiclePetrolTankHealth(veh))) / 3000.0, burstTyres(veh)
end

-- ai: the price of the AI mechanic.
local function priceOf(miss, tyres, workshop, ai)
    local P = Config.Price
    local base = math.max(P.min, P.full * miss + P.tyre * tyres) + (workshop and 0 or P.callOut)
    return math.floor(Economy.Price('service', math.floor(base * (ai and Config.Ai.PriceFactor or 1.0))))
end

-- Breakdowns and workshop cars are made by the server. The others belong to players and are never removed.
local function serverCar(t) return t.kind == 'road' or t.kind == 'lift' end

local function isJobCar(veh)
    for _, s in pairs(duty) do
        if s.veh == veh or (s.task and serverCar(s.task) and s.task.veh == veh) then return true end
    end
    return false
end

local function repairable(veh)
    local kind = GetVehicleType(veh)
    return (kind == 'automobile' or kind == 'bike') and not isJobCar(veh)
end

-- The car a customer means: the one they sit in, or else the nearest damaged one. Second value: an error key.
local function carFor(src)
    local pos, ped, best, gap, sound = posOf(src), GetPlayerPed(src), nil, Config.CarDistance, false
    if not pos then return nil, 'err_generic' end
    for _, veh in ipairs(GetAllVehicles()) do
        local d = #(GetEntityCoords(veh) - pos)
        if d <= gap and repairable(veh) and GetEntityRoutingBucket(veh) == GetPlayerRoutingBucket(src) then
            local driver = GetPedInVehicleSeat(veh, -1)
            local miss, tyres = damageOf(veh)
            if driver ~= 0 and driver ~= ped then -- somebody else's
            elseif GetVehicleEngineHealth(veh) <= -3900.0 then -- burnt out
            elseif miss < 0.01 and #tyres == 0 then sound = true
            else best, gap = veh, driver == ped and 0.0 or d end
        end
    end
    if best then return best end
    return nil, sound and 'err_undamaged' or 'err_no_car'
end

---------------------------------------------------------------- vehicles
local function setFuel(veh, value)
    if GetResourceState('rsg-fuel') == 'started' then exports['rsg-fuel']:SetFuel(veh, value)
    else Entity(veh).state:set('fuel', value, true) end
end

-- Makes a vehicle and waits until it exists. Returns nil when that fails.
local function makeVehicle(model, at, lift)
    local veh = CreateVehicleServerSetter(joaat(model), 'automobile', at.x, at.y, at.z + lift, at.w)
    local tries = 0
    while not exists(veh) and tries < 40 do Wait(50) tries = tries + 1 end
    if exists(veh) then return veh end
end

local function freeBay(bays, except)
    local vehicles = GetAllVehicles()
    for _, bay in ipairs(bays) do
        local clear = true
        for _, v in ipairs(vehicles) do
            if v ~= except and #(GetEntityCoords(v) - xyz(bay)) < 3.0 then clear = false break end
        end
        if clear then return bay end
    end
end

-- Parked traffic is moved off a spot. Returns false when a player's or a script's vehicle stands there.
local function clearSpot(spot)
    local parked = {}
    for _, v in ipairs(GetAllVehicles()) do
        if #(GetEntityCoords(v) - xyz(spot)) < 3.5 then
            local kind = GetEntityPopulationType(v) -- 2 to 5: made by the game itself
            if kind < 2 or kind > 5 or GetPedInVehicleSeat(v, -1) ~= 0 then return false end
            parked[#parked + 1] = v
        end
    end
    for _, v in ipairs(parked) do DeleteEntity(v) end
    return true
end

-- Gives a mechanic on duty a service vehicle; the one they had before goes. Returns an error key when that fails.
local function giveVehicle(src, s)
    if vehicleAt[src] and os.time() - vehicleAt[src] < Config.VehicleCooldown then return 'err_vehicle_cooldown' end
    if exists(s.veh) then
        for seat = -1, 2 do if GetPedInVehicleSeat(s.veh, seat) ~= 0 then return 'err_vehicle_used' end end
        remove(s.veh)
        s.veh, s.net = nil, nil
        Wait(500)
    end
    local bay = freeBay(W.bays)
    if not bay then return 'err_bays' end
    local veh = makeVehicle(Config.Vehicle.model, bay, 0.5)
    if not veh then return 'err_generic' end
    if duty[src] ~= s then remove(veh) return 'err_generic' end -- went off duty meanwhile
    SetVehicleNumberPlateText(veh, ('%s%04d'):format(Config.Vehicle.plate:sub(1, 4), math.random(0, 9999)))
    SetVehicleDoorsLocked(veh, 1)
    setFuel(veh, Config.Vehicle.fuel)
    s.veh, s.net, vehicleAt[src] = veh, NetworkGetNetworkIdFromEntity(veh), os.time()
    sendDuty(src)
end

---------------------------------------------------------------- jobs
local function newTask(kind, t)
    nextId = nextId + 1
    t.id, t.kind, t.step, t.stage, t.at = nextId, kind, 1, 'work', os.time()
    return t
end

local function rest(s, seconds) s.nextAt = os.time() + seconds end
local function between() return math.random(Config.Road.Next[1], Config.Road.Next[2]) end

-- The call is over for good.
local function closeCall(customer, key, kind)
    local c = calls[customer]
    if not c then return end
    calls[customer] = nil
    sendCustomer(customer, nil)
    if key then notify(customer, key, kind or 'warn') end
    local s = c.mechanic and duty[c.mechanic]
    if s and s.task and s.task.kind == 'call' and s.task.customer == customer then
        s.task = nil
        rest(s, between())
        if key then notify(c.mechanic, 'call_gone', 'warn') end
    end
    sendAll()
end

-- The mechanic who took the call is no longer coming.
local function releaseCall(customer)
    local c = calls[customer]
    if not c then return end
    c.state, c.mechanic, c.mechanicName, c.dist, c.begun, c.at = 'open', nil, nil, nil, nil, os.time()
    sendCustomer(customer, c)
    notify(customer, 'mechanic_gone', 'warn')
end

-- Takes the job away from a mechanic. later: milliseconds before a car the server made is removed.
local function dropTask(src, s, wait, later)
    local t = s.task
    if not t then return end
    s.task = nil
    rest(s, wait)
    if t.kind == 'call' then releaseCall(t.customer)
    elseif t.kind == 'plate' then
        if t.customer ~= src and core:GetCitizenId(t.customer) == t.cid then notify(t.customer, 'plate_stopped', 'warn') end
    elseif t.veh then
        local veh = t.veh
        if later == 0 then remove(veh) else SetTimeout(later or 6000, function() remove(veh) end) end
    end
    sendAll()
end

local function newRoad(src, s)
    local pos, R = GetEntityCoords(s.veh), Config.Road
    local taken, near = {}, {}
    if s.lastSpot then taken[s.lastSpot] = true end
    for _, o in pairs(duty) do if o.task and o.task.spot then taken[o.task.spot] = true end end
    for i, spot in ipairs(Config.Spots) do
        local d = flat(pos, spot)
        if not taken[i] and d >= R.Distance.min and d <= R.Distance.max then near[#near + 1] = i end
    end
    if #near == 0 then return rest(s, 30) end
    local spot = near[math.random(#near)]
    local km = flat(pos, Config.Spots[spot]) / 1000
    local steps = { 'bonnet' }
    if math.random(100) <= R.WheelChance then steps[2] = WHEELS[math.random(#WHEELS)].name end
    s.lastSpot = spot
    s.task = newTask('road', { spot = spot, steps = steps, km = km, from = pos, model = Config.RoadCars[math.random(#Config.RoadCars)],
        pay = math.floor(Economy.Price('fare', math.floor(R.Pay.base + R.Pay.perKm * km))) })
    sendDuty(src)
    notify(src, 'road_new', 'info')
end

local function spawnRoad(src, s, t)
    local spot = Config.Spots[t.spot]
    t.making = true
    local veh = clearSpot(spot) and makeVehicle(t.model, spot, 0.5)
    if duty[src] ~= s or s.task ~= t then return remove(veh or nil) end -- the shift or the job ended meanwhile
    if not veh then
        notify(src, 'road_gone', 'warn')
        return dropTask(src, s, 5)
    end
    SetVehicleDoorsLocked(veh, 2)
    t.veh, t.net, t.madeAt = veh, NetworkGetNetworkIdFromEntity(veh), os.time()
    sendDuty(src)
end

-- Pays for a breakdown or a workshop car. The task is already closed by now, so it can never be paid twice.
local function payJob(src, s, t, sum, key, ...)
    if sum > 0 and not core:AddMoney(src, Config.PayTo, sum, 'job:mechanic') then
        sum = 0
        notify(src, 'err_generic', 'error')
    else
        notify(src, key, 'success', 'money', ...)
        addReputation(src, t.kind)
    end
    s.done, s.total = s.done + 1, s.total + sum
    log(Config.LogJobs, 'job', { src = src, title = t.kind == 'road' and 'Breakdown repaired' or 'Workshop car delivered', level = 'success', fields = {
        { name = 'Car', value = t.model }, { name = 'Distance', value = ('%.1f km'):format(t.km) }, { name = 'Paid', value = '$' .. sum } } })
end

-- The game of whoever controls the car makes it like new.
local function fixCar(veh)
    local owner = NetworkGetEntityOwner(veh)
    if owner and owner > 0 then TriggerClientEvent('rsg-mechanic:client:fix', owner, NetworkGetNetworkIdFromEntity(veh)) end
end

local function finishRoad(src, s, t)
    s.task = nil
    rest(s, between())
    SetVehicleDoorsLocked(t.veh, 1)
    fixCar(t.veh)
    TriggerClientEvent('rsg-mechanic:client:goodbye', src, t.net) -- the customer gets in and drives off
    SetTimeout(Config.Road.LeaveSeconds * 1000, function() remove(t.veh) end)
    payJob(src, s, t, t.pay, 'paid', t.pay)
    sendDuty(src)
end

-- Takes the price from the customer. Returns false when no account covers it.
local function charge(customer, amount)
    for _, account in ipairs(Config.PayFrom) do
        if (core:GetMoney(customer, account) or 0) >= amount and core:RemoveMoney(customer, account, amount, 'service:repair') then return true end
    end
    return false
end
local function canPay(customer, amount)
    for _, account in ipairs(Config.PayFrom) do if (core:GetMoney(customer, account) or 0) >= amount then return true end end
    return false
end

---------------------------------------------------------------- custom number plates (rsg-dealership keeps the plates and the rules for them)
-- Takes the price from the first account that covers it. Returns the account.
local function chargePlate(customer, amount)
    for _, account in ipairs(Config.PayFrom) do
        if (core:GetMoney(customer, account) or 0) >= amount and core:RemoveMoney(customer, account, amount, 'service:plate') then return account end
    end
end

local function dealer(name, net, text)
    if GetResourceState('rsg-dealership') ~= 'started' then return nil, 'err_generic' end
    local called, res, err = pcall(function() return exports['rsg-dealership'][name](nil, net, text) end)
    if not called then
        print(('^1[rsg-mechanic] %s: %s^0'):format(name, res))
        return nil, 'err_generic'
    end
    return res, err
end

-- The plate is ready: the owner pays, then the car gets it. Returns an error key when that is not possible.
local function finishPlate(src, s, t)
    local text, err = dealer('CheckPlate', t.net, t.text) -- somebody else can have taken it meanwhile
    if s.task ~= t then return 'err_no_job' end
    if not text then
        dropTask(src, s, 5)
        return err
    end
    local customer, own = t.customer, t.customer == src
    local pos = core:GetCitizenId(customer) == t.cid and posOf(customer)
    if not pos or #(pos - GetEntityCoords(t.veh)) > Config.Plates.OwnerDistance then return 'err_plate_owner' end
    local account = chargePlate(customer, t.price)
    if not account then
        if not own then notify(customer, 'err_plate_funds', 'error', 'money') end
        return own and 'err_plate_funds' or 'err_customer_funds'
    end
    s.finishing = true
    local plate, old = dealer('SetPlate', t.net, text)
    s.finishing = nil
    if s.task == t then s.task = nil end
    rest(s, 5)
    if not plate then
        core:PayCharacter(t.cid, account, t.price, 'refund:plate')
        if duty[src] == s then sendDuty(src) end
        return old
    end
    local tax = Economy.Collect(t.price, 'service:plate') or 0
    local sum = math.max(0, math.min(t.pay, t.price - math.ceil(tax)))
    if sum > 0 and (duty[src] ~= s or not core:AddMoney(src, Config.PayTo, sum, 'job:mechanic')) then sum = 0 end
    if sum > 0 then notify(src, 'paid', 'success', 'money', sum) end
    if own then notify(src, 'plate_done', 'success', nil, plate, t.price)
    else
        notify(customer, 'plate_done', 'success', nil, plate, t.price)
        if duty[src] == s and mayRepute(src, customer) then addReputation(src, 'plate') end
    end
    s.total = s.total + sum
    if duty[src] == s then sendDuty(src) end
    log(Config.LogPlates, 'plate', { src = src, target = not own and customer or nil, title = 'Custom number plate fitted', level = 'success', fields = {
        { name = 'Old plate', value = old }, { name = 'New plate', value = plate }, { name = 'Price', value = '$' .. t.price }, { name = 'To the mechanic', value = '$' .. sum } } })
end

-- Returns an error key when the customer cannot pay after all.
local function finishCall(src, s, t)
    local customer, c = t.customer, calls[t.customer]
    if not c then return 'err_no_call' end
    if not charge(customer, t.pay) then
        notify(customer, 'err_funds', 'error', 'money', t.pay)
        return 'err_customer_funds'
    end
    calls[customer], s.task = nil, nil -- before paying, so one repair can never be paid twice
    rest(s, between())
    sendCustomer(customer, nil)
    fixCar(t.veh)
    local tax = Economy.Collect(t.pay, 'service:repair') or 0
    local sum = math.max(0, t.pay - math.floor(tax))
    if sum > 0 and not core:AddMoney(src, Config.PayTo, sum, 'job:mechanic') then
        sum = 0
        notify(src, 'err_generic', 'error')
    else
        notify(src, 'paid', 'success', 'money', sum)
    end
    if mayRepute(src, customer) then addReputation(src, 'call') end
    notify(customer, 'repaired', 'success', nil, t.pay)
    s.done, s.total = s.done + 1, s.total + sum
    sendAll()
    log(Config.LogRepair, 'repair', { src = src, target = customer, title = 'Car repaired by a mechanic', level = 'success', fields = {
        { name = 'Plate', value = GetVehicleNumberPlateText(t.veh) or '-' }, { name = 'Place', value = t.workshop and 'Workshop' or 'On the road' },
        { name = 'Price', value = '$' .. t.pay }, { name = 'To the mechanic', value = '$' .. sum } } })
end

---------------------------------------------------------------- duty
-- One request at a time per player: some of the ones below wait for a vehicle.
local function guarded(name, fn)
    Callback.register(name, function(src, ...)
        if busy[src] then return fail('err_generic') end
        busy[src] = true
        local ok, res = pcall(fn, src, ...)
        busy[src] = nil
        if not ok then print(('^1[rsg-mechanic] %s failed: %s^0'):format(name, res)) return fail('err_generic') end
        return res
    end)
end

-- now: the player is gone, so nobody has to get out of a car first.
local function endDuty(src, reason, now)
    local s = duty[src]
    if not s then return false end
    dropTask(src, s, 0, now and 0 or 6000)
    duty[src] = nil
    TriggerClientEvent('rsg-mechanic:client:duty', src, nil) -- also at the character screen, where the player stays connected
    if now then
        remove(s.veh)
    else
        notify(src, reason, reason == 'duty_ended' and 'success' or 'warn')
        if s.done > 0 or s.total > 0 then notify(src, 'duty_summary', 'info', 'money', s.done, s.total) end
        SetTimeout(6000, function() remove(s.veh) end)
    end
    log(Config.LogDuty, 'duty', { src = src, title = 'Mechanic went off duty', level = 'info', fields = {
        { name = 'Jobs', value = tostring(s.done) }, { name = 'Earned', value = '$' .. s.total },
        { name = 'Minutes', value = tostring((os.time() - s.started) // 60) }, { name = 'End', value = reason } } })
    return true
end

guarded('hire', function(src)
    if not core:GetPlayerData(src) then return fail('err_generic') end
    if not Config.OpenHiring then return fail('err_closed') end
    if core:IsDead(src) or not atDoor(src) then return fail('err_door') end
    if core:HasJob(src, Config.Job) then return fail('err_switch') end
    if Employment.Apply(src, Config.Job) then return { ok = true } end -- rsg-jobcentre decides who gets the job
    if core:JobLimitReached(src, Config.Job) then return fail('err_limit') end
    if not core:SetJob(src, Config.Job, Config.Grade) then return fail('err_generic') end
    log(Config.LogHire, 'hire', { src = src, title = 'Hired as a mechanic', level = 'info' })
    notify(src, 'hired', 'success', 'briefcase')
    return { ok = true }
end)

guarded('start', function(src)
    if duty[src] then return fail('err_on_duty') end
    if core:IsDead(src) ~= false then return fail('err_generic') end
    if not working(src) then return fail(core:HasJob(src, Config.Job) and 'err_switch' or 'err_job') end
    if not atDoor(src) then return fail('err_door') end
    local now = os.time()
    if startedAt[src] and now - startedAt[src] < Config.StartCooldown then return fail('err_duty_cooldown') end
    startedAt[src] = now
    local s = { started = now, done = 0, total = 0, nextAt = now + Config.Road.First }
    duty[src] = s
    sendDuty(src)
    notify(src, 'duty_started', 'success')
    local err = giveVehicle(src, s) -- on duty with or without one
    if err and duty[src] == s then notify(src, err, 'warn') end
    return { ok = true }
end)

guarded('stop', function(src)
    if not endDuty(src, 'duty_ended') then return fail('err_not_on_duty') end
    return { ok = true }
end)

guarded('vehicle', function(src)
    if not available(src) then return fail('err_not_on_duty') end
    if not atDoor(src) then return fail('err_door') end
    local err = giveVehicle(src, duty[src])
    if err then return fail(err) end
    notify(src, 'vehicle_ready', 'success')
    return { ok = true }
end)

---------------------------------------------------------------- customers
local function hasPhone(src)
    if not Config.RequireItem or atWorkshop(posOf(src)) then return true end
    local ok, count = pcall(function() return exports['rsg-inventory']:GetItemCount(src, Config.Item) end)
    return ok and (count or 0) > 0
end

local function aiFor(src) return Config.Ai.Enabled and countFor(src) == 0 end

local function offer(src)
    if not core:GetPlayerData(src) then return nil, 'err_generic' end
    if core:IsDead(src) then return nil, 'err_generic' end
    if not hasPhone(src) then return nil, 'err_phone' end
    local veh, err = carFor(src)
    if not veh then return nil, err end
    local miss, tyres = damageOf(veh)
    local workshop, ai = atWorkshop(GetEntityCoords(veh)), aiFor(src)
    return { veh = veh, net = NetworkGetNetworkIdFromEntity(veh), model = GetEntityModel(veh), plate = GetVehicleNumberPlateText(veh),
        damage = math.max(1, math.floor(miss * 100 + 0.5)), tyres = #tyres, workshop = workshop,
        price = priceOf(miss, #tyres, workshop, ai), cheaper = not workshop and priceOf(miss, #tyres, true, ai) or nil }
end

Callback.register('info', function(src)
    local c = calls[src]
    if c then
        return { ok = true, mechanics = countFor(src), call = { state = c.state, mechanic = c.mechanicName, dist = c.dist, price = c.quote, working = c.begun } }
    end
    local o, err = offer(src)
    if not o then return { ok = err ~= 'err_phone' and err ~= 'err_generic', err = err, mechanics = countFor(src), ai = Config.Ai.Enabled } end
    return { ok = true, mechanics = countFor(src), ai = Config.Ai.Enabled, car = { net = o.net, model = o.model, plate = o.plate, damage = o.damage, tyres = o.tyres,
        workshop = o.workshop, price = o.price, cheaper = o.cheaper } }
end)

guarded('call', function(src, net, price)
    if calls[src] then return fail('err_called') end
    if countFor(src) == 0 and not Config.Ai.Enabled then return fail('err_no_mechanic') end
    local now = os.time()
    if calledAt[src] and now - calledAt[src] < Config.CallCooldown then return fail('err_call_cooldown') end
    local o, err = offer(src)
    if not o then return fail(err) end
    if o.net ~= net or type(price) ~= 'number' or o.price > price then return fail('err_changed') end -- not what the customer saw
    for _, c in pairs(calls) do if c.veh == o.veh then return fail('err_called') end end
    if not canPay(src, o.price) then return fail('err_no_money') end
    calledAt[src] = now
    nextId = nextId + 1
    calls[src] = { id = nextId, veh = o.veh, net = o.net, quote = o.price, model = o.model, at = now, state = 'open' }
    sendCustomer(src, calls[src])
    sendAll()
    for mechanic in pairs(duty) do
        if mechanic ~= src and available(mechanic) then notify(mechanic, 'new_call', 'info', 'phone') end
    end
    return { ok = true }
end)

guarded('cancelCall', function(src)
    local c = calls[src]
    if not c then return fail('err_no_call') end
    local mechanic = c.mechanic
    local w = mechanic and duty[mechanic] and duty[mechanic].work
    if w and GetGameTimer() - w.ms < Config.StepSeconds * 3000 then return fail('err_begun') end
    if c.state == 'ai' and c.begun and os.time() - c.begunAt < 90 then return fail('err_begun') end
    closeCall(src)
    if mechanic then notify(mechanic, 'call_cancelled', 'warn', 'phone') end
    return { ok = true }
end)

---------------------------------------------------------------- the AI mechanic
local function sendAi(customer, c)
    c.state, c.aiAt, c.mechanicName = 'ai', os.time(), L('ai_name')
    sendCustomer(customer, c)
    notify(customer, 'ai_coming', 'success')
    sendAll()
    TriggerClientEvent('rsg-mechanic:client:ai', customer, { id = c.id, net = c.net,
        indoor = GetEntityRoutingBucket(c.veh) ~= 0 or inside(GetEntityCoords(c.veh)) })
end

-- The customer's game makes and moves the AI mechanic. The server believes it when its ped is really there, next to a parked car.
local function aiAt(src, id, net)
    local c = calls[src]
    if not c or c.id ~= id or c.state ~= 'ai' or not exists(c.veh) then return nil, 'err_no_call' end
    if math.type(net) ~= 'integer' or os.time() - c.aiAt < Config.Ai.MinSeconds then return nil, 'err_generic' end
    local ped = NetworkGetEntityFromNetworkId(net)
    if not exists(ped) or GetEntityType(ped) ~= 1 or IsPedAPlayer(ped) or GetEntityModel(ped) & 0xFFFFFFFF ~= joaat(Config.Ai.Ped) & 0xFFFFFFFF
        or GetEntityRoutingBucket(ped) ~= GetEntityRoutingBucket(c.veh) then return nil, 'err_generic' end
    if #(GetEntityCoords(ped) - GetEntityCoords(c.veh)) > 8.0 then return nil, 'err_car_far' end
    if #(GetEntityVelocity(c.veh)) > 1.0 then return nil, 'err_moving' end
    return c
end

guarded('aiStart', function(src, id, net)
    local c, err = aiAt(src, id, net)
    if not c then return fail(err) end
    if c.begun then return { ok = true } end
    local miss, tyres = damageOf(c.veh)
    if miss < 0.01 and #tyres == 0 then
        closeCall(src, 'err_undamaged')
        return fail('err_undamaged')
    end
    local price = math.min(c.quote, priceOf(miss, #tyres, atWorkshop(GetEntityCoords(c.veh)), true)) -- never more than the customer agreed to
    if not canPay(src, price) then
        notify(src, 'err_funds', 'error', 'money', price)
        closeCall(src)
        return fail('err_no_money')
    end
    c.quote, c.begun, c.begunAt = price, true, os.time()
    sendCustomer(src, c)
    return { ok = true }
end)

guarded('aiDone', function(src, id, net)
    local c, err = aiAt(src, id, net)
    if not c then return fail(err) end
    if not c.begun or os.time() - c.begunAt < Config.Ai.StepSeconds - 1 then return fail('err_generic') end
    local paid = charge(src, c.quote)
    closeCall(src)
    if not paid then
        notify(src, 'err_funds', 'error', 'money', c.quote)
        return fail('err_no_money')
    end
    fixCar(c.veh)
    Economy.Collect(c.quote, 'service:repair')
    notify(src, 'repaired', 'success', nil, c.quote)
    log(Config.LogAi, 'ai', { src = src, title = 'Car repaired by the AI mechanic', level = 'info', fields = {
        { name = 'Plate', value = GetVehicleNumberPlateText(c.veh) or '-' }, { name = 'Price', value = '$' .. c.quote } } })
    return { ok = true }
end)

guarded('aiFailed', function(src, id)
    local c = calls[src]
    if c and c.id == id and c.state == 'ai' then closeCall(src, 'ai_failed') end
    return { ok = true }
end)

---------------------------------------------------------------- taking and dropping work
guarded('accept', function(src, id)
    if not available(src) then return fail('err_not_on_duty') end
    local s = duty[src]
    if s.task and s.task.kind ~= 'road' then return fail('err_has_job') end
    if s.task and (s.task.step > 1 or s.work) then return fail('err_has_job') end
    for customer, c in pairs(calls) do
        if c.id == id and customer ~= src then
            if c.state ~= 'open' then return fail('err_call_taken') end
            if not exists(c.veh) then return fail('err_no_call') end
            if s.task then dropTask(src, s, 0) end
            c.state, c.mechanic, c.mechanicName, c.takenAt = 'taken', src, nameOf(src), os.time()
            s.task = newTask('call', { customer = customer, customerName = nameOf(customer), veh = c.veh, net = c.net, pay = c.quote, steps = {} })
            sendCustomer(customer, c)
            notify(customer, 'mechanic_coming', 'success', nil, c.mechanicName)
            sendAll()
            return { ok = true }
        end
    end
    return fail('err_no_call')
end)

guarded('drop', function(src)
    local s = duty[src]
    if not s then return fail('err_not_on_duty') end
    if not s.task then return fail('err_no_job') end
    s.work = nil
    notify(src, 'job_dropped', 'info')
    dropTask(src, s, Config.CancelCooldown)
    return { ok = true }
end)

guarded('lift', function(src)
    if not Config.Lift.Enabled or not available(src) then return fail('err_not_on_duty') end
    local s, pos, now = duty[src], posOf(src), os.time()
    if not pos or #(pos - W.board) > 6.0 then return fail('err_generic') end
    if s.task and (s.task.kind ~= 'road' or s.task.step > 1) then return fail('err_has_job') end
    if liftAt[src] and now - liftAt[src] < Config.Lift.Cooldown then return fail('err_lift_cooldown') end
    local spot, onLift = freeBay({ W.lift }), true
    if not spot then spot, onLift = freeBay(W.floor), false end
    if not spot then return fail('err_full') end
    local near, C = {}, Config.Lift
    for i, d in ipairs(Config.Drops) do
        local gap = flat(W.garage, d)
        if gap >= C.Distance.min and gap <= C.Distance.max then near[#near + 1] = i end
    end
    if #near == 0 then return fail('err_generic') end
    local model = Config.LiftCars[math.random(#Config.LiftCars)]
    if s.task then dropTask(src, s, 0) end
    liftAt[src] = now
    local veh = makeVehicle(model, spot, 0.1)
    if not veh then return fail('err_generic') end
    if duty[src] ~= s or s.task then remove(veh) return fail('err_generic') end
    SetVehicleDoorsLocked(veh, 2)
    setFuel(veh, 60)
    local wheels, steps = { 'wheel_lf', 'wheel_rf', 'wheel_lr', 'wheel_rr' }, { 'bonnet' }
    while #steps < math.min(C.Steps, 5) do steps[#steps + 1] = table.remove(wheels, math.random(#wheels)) end
    local drop = near[math.random(#near)]
    local km = flat(W.garage, Config.Drops[drop]) / 1000
    s.task = newTask('lift', { veh = veh, net = NetworkGetNetworkIdFromEntity(veh), model = model, steps = steps, drop = drop, km = km, onLift = onLift, madeAt = now,
        pay = math.floor(Economy.Price('fare', math.floor(C.Pay.base + C.Pay.perKm * km))),
        careful = C.Pay.careful > 0 and math.floor(Economy.Price('fare', C.Pay.careful)) or 0 })
    sendDuty(src)
    notify(src, 'lift_new', 'info')
    return { ok = true }
end)

---------------------------------------------------------------- the work
-- The job the client talks about, when the mechanic really stands next to the car and it is parked.
local function jobAt(src, id)
    local s = duty[src]
    local t = s and s.task
    if not t or t.id ~= id or t.stage ~= 'work' or not available(src) or not exists(t.veh) then return nil, 'err_no_job' end
    if GetPlayerRoutingBucket(src) ~= GetEntityRoutingBucket(t.veh) then return nil, 'err_no_job' end
    local pos = posOf(src)
    if not pos or #(pos - GetEntityCoords(t.veh)) > 6.5 or GetVehiclePedIsIn(GetPlayerPed(src), false) ~= 0 then return nil, 'err_car_far' end
    if #(GetEntityVelocity(t.veh)) > 1.0 then return nil, 'err_moving' end
    return s, t
end

-- A customer's car: what has to be done and what it costs is settled when the work begins.
local function planCall(t)
    local c = calls[t.customer]
    if not c then return 'err_no_call' end
    local miss, tyres = damageOf(t.veh)
    if miss < 0.01 and #tyres == 0 then return 'err_undamaged' end
    local workshop = atWorkshop(GetEntityCoords(t.veh))
    local price = math.min(c.quote, priceOf(miss, #tyres, workshop)) -- never more than the customer agreed to
    if not canPay(t.customer, price) then
        notify(t.customer, 'err_funds', 'error', 'money', price)
        return 'err_customer_funds'
    end
    local steps, max = { 'bonnet' }, Config.MaxSteps[workshop and 'workshop' or 'road']
    for _, w in ipairs(tyres) do if #steps < max then steps[#steps + 1] = w end end
    t.steps, t.pay, t.workshop = steps, price, workshop
    c.begun = true
    sendCustomer(t.customer, c)
end

guarded('stepStart', function(src, id)
    local s, t = jobAt(src, id)
    if not s then return fail(t) end
    if t.kind == 'call' and #t.steps == 0 then
        local err = planCall(t)
        if err then return fail(err) end
        sendDuty(src)
    elseif t.kind == 'road' and t.step == 1 then
        local dist, took = flat(t.from, GetEntityCoords(t.veh)), os.time() - t.at
        if took + 1 < dist / Config.MaxSpeed then
            flag(src, 'mechanic_breakdown', ('%dm in %ds'):format(math.floor(dist), took), 4)
            return fail('err_generic')
        end
    end
    if t.kind == 'plate' and not atWorkshop(GetEntityCoords(t.veh)) then return fail('err_plate_workshop') end
    s.work = { id = id, step = t.step, ms = GetGameTimer() }
    return { ok = true }
end)

guarded('stepStop', function(src)
    if duty[src] then duty[src].work = nil end
    return { ok = true }
end)

guarded('stepDone', function(src, id)
    local s, t = jobAt(src, id)
    if not s then return fail(t) end
    local w = s.work
    if not w or w.id ~= id or w.step ~= t.step or GetGameTimer() - w.ms < Config.StepSeconds * 1000 - 500 then return fail('err_generic') end
    s.work = nil
    if t.step < #t.steps then
        t.step = t.step + 1
        sendDuty(src)
        return { ok = true }
    end
    if t.kind == 'call' then
        local err = finishCall(src, s, t)
        if err then return fail(err) end
    elseif t.kind == 'road' then
        finishRoad(src, s, t)
    elseif t.kind == 'plate' then
        local err = finishPlate(src, s, t)
        if err then return fail(err) end
    else
        t.stage = 'deliver'
        SetVehicleDoorsLocked(t.veh, 1)
        fixCar(t.veh)
        sendDuty(src)
        notify(src, 'lift_ready', 'success')
    end
    return { ok = true }
end)

guarded('deliver', function(src, id)
    local s = duty[src]
    local t = s and s.task
    if not t or t.id ~= id or t.stage ~= 'deliver' or not t.outAt or not available(src) or not exists(t.veh) then return fail('err_no_job') end
    if GetPedInVehicleSeat(t.veh, -1) ~= GetPlayerPed(src) then return fail('err_no_job') end
    local drop, pos = Config.Drops[t.drop], GetEntityCoords(t.veh)
    if flat(pos, drop) > Config.Lift.DropRadius + 4.0 or math.abs(pos.z - drop.z) > 8.0 then return fail('err_generic') end
    local dist, took = flat(W.garage, drop), os.time() - t.outAt
    if took + 1 < dist / Config.MaxSpeed then
        flag(src, 'mechanic_delivery', ('%dm in %ds'):format(math.floor(dist), took), 4)
        return fail('err_generic')
    end
    local careful = t.careful > 0 and (t.body or 1000.0) - GetVehicleBodyHealth(t.veh) <= Config.Lift.CarefulDamage and t.careful or 0
    s.task = nil
    rest(s, between())
    local veh = t.veh
    SetTimeout(8000, function() remove(veh) end)
    payJob(src, s, t, t.pay + careful, careful > 0 and 'paid_careful' or 'paid', t.pay, careful > 0 and careful or nil)
    sendDuty(src)
    if Config.Lift.RideBackSeconds > 0 then
        rides[src] = { at = os.time(), pos = drop }
        TriggerClientEvent('rsg-mechanic:client:ride', src, Config.Lift.RideBackSeconds)
    end
    return { ok = true }
end)

guarded('ride', function(src)
    local r, pos = rides[src], posOf(src)
    if not r or not available(src) or held(src) or os.time() - r.at > Config.Lift.RideBackSeconds + 3 then return fail('err_generic') end
    if not pos or flat(pos, r.pos) > 60.0 or GetVehiclePedIsIn(GetPlayerPed(src), false) ~= 0 then return fail('err_ride') end
    rides[src] = nil
    grace(src)
    return { ok = true, pos = W.doorOut }
end)

---------------------------------------------------------------- ordering a number plate
local function closeOffer(customer)
    if not offers[customer] then return end
    offers[customer] = nil
    TriggerClientEvent('rsg-mechanic:client:plateOffer', customer, nil)
end

-- May this mechanic start on a plate now? Returns an error key when not.
local function plateReady(src)
    local P = Config.Plates
    if not P.Enabled then return 'err_generic' end
    if not available(src) then return 'err_not_on_duty' end
    if (core:GetJob(src).grade or 0) < P.Grade then return 'err_plate_grade' end
    local s = duty[src]
    if s.task and (s.task.kind ~= 'road' or s.task.step > 1 or s.work) then return 'err_has_job' end
end

-- The car, when the mechanic stands next to it at the workshop and its owner is there too. Second value: an error key.
local function plateCar(src, net)
    local P = Config.Plates
    local veh = math.type(net) == 'integer' and NetworkGetEntityFromNetworkId(net)
    if not exists(veh) or GetEntityType(veh) ~= 2 then return nil, 'err_plate_car' end
    local pos, at = posOf(src), GetEntityCoords(veh)
    if not pos or #(pos - at) > P.Distance or GetPlayerRoutingBucket(src) ~= GetEntityRoutingBucket(veh) then return nil, 'err_car_far' end
    if not atWorkshop(at) then return nil, 'err_plate_workshop' end
    if #(GetEntityVelocity(veh)) > 1.0 then return nil, 'err_moving' end
    local car = dealer('GetSpawnedCar', net)
    if not car then return nil, 'err_plate_car' end
    for _, s in pairs(duty) do if s.task and s.task.veh == veh then return nil, 'err_plate_busy' end end
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        if core:GetCitizenId(id) == car.owner then
            local p = posOf(id)
            if not p or #(p - at) > P.OwnerDistance or core:IsDead(id) then break end
            local base = id == src and P.Price * (100 - P.Share) / 100 or P.Price
            local price = math.max(1, math.floor(Economy.Price('service', math.floor(base))))
            return { veh = veh, net = net, customer = id, cid = car.owner, plate = car.plate, price = price, pay = id == src and 0 or math.floor(price * P.Share / 100) }
        end
    end
    return nil, 'err_plate_owner'
end

local function beginPlate(src, o)
    local s = duty[src]
    if s.task then dropTask(src, s, 0) end
    s.task = newTask('plate', { customer = o.customer, cid = o.cid, customerName = o.customer ~= src and nameOf(o.customer) or nil,
        veh = o.veh, net = o.net, text = o.text, price = o.price, pay = o.pay, steps = { 'plate' } })
    sendAll()
end

guarded('plateInfo', function(src, net)
    local err = plateReady(src)
    if err then return fail(err) end
    local c, bad = plateCar(src, net)
    if not c then return fail(bad) end
    return { ok = true, model = GetEntityModel(c.veh), plate = c.plate, price = c.price, pay = c.pay, own = c.customer == src }
end)

guarded('plateOrder', function(src, net, text, price)
    local now, P = os.time(), Config.Plates
    local err = plateReady(src)
    if err then return fail(err) end
    for _, o in pairs(offers) do if o.mechanic == src then return fail('err_plate_wait') end end
    local c, bad = plateCar(src, net)
    if not c then return fail(bad) end
    if type(price) ~= 'number' or c.price > price then return fail('err_changed') end
    c.text, bad = dealer('CheckPlate', net, text)
    if not c.text then return fail(bad) end
    err = plateReady(src) -- the database was asked meanwhile
    if err then return fail(err) end
    if c.customer == src then
        if not canPay(src, c.price) then return fail('err_plate_funds') end
        beginPlate(src, c)
        return { ok = true }
    end
    if plateAt[src] and now - plateAt[src] < P.OfferCooldown then return fail('err_plate_wait') end
    if offers[c.customer] then return fail('err_plate_busy') end
    nextId = nextId + 1
    plateAt[src], c.mechanic, c.id = now, src, nextId
    offers[c.customer] = c
    TriggerClientEvent('rsg-mechanic:client:plateOffer', c.customer, { id = c.id, mechanic = nameOf(src), model = GetEntityModel(c.veh), plate = c.plate, text = c.text, price = c.price })
    SetTimeout(P.OfferSeconds * 1000, function()
        if offers[c.customer] ~= c then return end
        closeOffer(c.customer)
        if duty[src] then notify(src, 'plate_no_answer', 'warn') end
    end)
    return { ok = true, asked = true }
end)

guarded('plateAnswer', function(src, id, yes)
    local o = offers[src]
    if not o or o.id ~= id then return fail('err_plate_late') end
    offers[src] = nil
    local mechanic = o.mechanic
    if yes ~= true then
        notify(mechanic, 'plate_declined', 'warn')
        return { ok = true }
    end
    local c
    local err = plateReady(mechanic)
    if not err then c, err = plateCar(mechanic, o.net) end
    err = err or plateReady(mechanic) -- plateCar waits for the database
    if not err and (c.veh ~= o.veh or c.customer ~= src) then err = 'err_plate_car' end
    if not err and not canPay(src, o.price) then err = 'err_plate_funds' end
    if err then
        notify(mechanic, err == 'err_plate_funds' and 'err_customer_funds' or err, 'warn')
        return fail(err == 'err_plate_funds' and err or 'err_plate_late')
    end
    beginPlate(mechanic, o)
    notify(mechanic, 'plate_agreed', 'success')
    return { ok = true }
end)

---------------------------------------------------------------- in and out of the workshop
-- The vehicle a player drives, with everybody in it; nil on foot, false as a passenger.
local function drivenBy(src)
    local ped = GetPlayerPed(src)
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 then return nil end
    if GetPedInVehicleSeat(veh, -1) ~= ped then return false end
    return veh
end

local function moveCar(src, veh)
    local people = {}
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        if GetVehiclePedIsIn(GetPlayerPed(id), false) == veh then
            grace(id)
            if id ~= src then people[#people + 1] = id end
        end
    end
    for _, id in ipairs(people) do TriggerClientEvent('rsg-mechanic:client:passenger', id) end
end

guarded('enter', function(src)
    local pos = posOf(src)
    if not pos or core:IsDead(src) or held(src) or GetPlayerRoutingBucket(src) ~= 0 then return fail('err_generic') end
    if not available(src) and (not calls[src] or calls[src].state == 'ai') then return fail('err_no_entry') end
    local veh = drivenBy(src)
    if veh == false then return fail('err_generic') end
    if not veh then
        if not atDoor(src) then return fail('err_door') end
        grace(src)
        return { ok = true, pos = W.footIn }
    end
    if #(pos - W.garage) > W.garageDistance + 5.0 then return fail('err_generic') end
    local kind = GetVehicleType(veh)
    if kind ~= 'automobile' and kind ~= 'bike' then return fail('err_too_big') end
    local bay = freeBay(W.floor, veh)
    if not bay then return fail('err_full') end
    moveCar(src, veh)
    return { ok = true, pos = bay }
end)

guarded('exit', function(src)
    local pos = posOf(src)
    if not pos or GetPlayerRoutingBucket(src) ~= 0 or #(pos - W.exit) > 12.0 then return fail('err_generic') end
    local veh = drivenBy(src)
    if veh == false then return fail('err_generic') end
    if not veh then
        grace(src)
        return { ok = true, pos = W.doorOut }
    end
    local bay = freeBay(W.bays, veh)
    if not bay then return fail('err_bays') end
    for mechanic, s in pairs(duty) do
        local t = s.task
        if t and t.kind == 'lift' and t.veh == veh then
            if mechanic ~= src or t.stage ~= 'deliver' then return fail('err_not_finished') end
            if not t.outAt then
                t.outAt, t.body = os.time(), GetVehicleBodyHealth(veh)
                sendDuty(src)
            end
        end
    end
    moveCar(src, veh)
    return { ok = true, pos = bay }
end)

---------------------------------------------------------------- once a second
local function tickCall(customer, c, now)
    if not exists(c.veh) then return closeCall(customer, 'call_car_gone') end
    if c.state == 'open' then
        if countFor(customer) == 0 then
            if not Config.Ai.Enabled then return closeCall(customer, 'err_no_mechanic') end
            if now - c.at >= Config.Ai.Delay then sendAi(customer, c) end
        elseif now - c.at > Config.AnswerSeconds then
            if Config.Ai.Enabled and Config.Ai.WhenNoAnswer then return sendAi(customer, c) end
            closeCall(customer, 'no_answer')
        end
        return
    end
    if c.state == 'ai' then
        local pos = posOf(customer)
        if pos and #(pos - GetEntityCoords(c.veh)) > Config.Ai.MaxAway then return closeCall(customer, 'ai_left') end
        if now - c.aiAt > Config.Ai.GiveUpSeconds then closeCall(customer, 'ai_failed') end
        return
    end
    if not c.begun and now - c.takenAt > Config.ArriveSeconds then
        local s = duty[c.mechanic]
        notify(c.mechanic, 'job_timeout', 'warn')
        return dropTask(c.mechanic, s, Config.CancelCooldown)
    end
    local a = posOf(c.mechanic)
    local dist = a and math.floor(#(a - GetEntityCoords(c.veh)) / 10 + 0.5) * 10
    if dist and dist ~= c.dist and now % 3 == 0 then
        c.dist = dist
        sendCustomer(customer, c)
    end
end

local function tickDuty(src, s, now)
    if core:IsDead(src) ~= false then return endDuty(src, 'end_dead') end
    if not working(src) then return endDuty(src, 'end_job') end
    local t = s.task
    if not t then
        if Config.Road.Enabled and now >= s.nextAt and exists(s.veh) and GetPedInVehicleSeat(s.veh, -1) == GetPlayerPed(src)
            and not inside(posOf(src)) then newRoad(src, s) end
        return
    end
    if t.kind == 'call' then return end
    if t.kind == 'plate' then
        if exists(t.veh) and core:GetCitizenId(t.customer) == t.cid and atWorkshop(GetEntityCoords(t.veh)) and now - t.at <= Config.Plates.Timeout then return end
        if s.finishing then return end -- being paid right now
        notify(src, now - t.at > Config.Plates.Timeout and 'job_timeout' or 'plate_gone', 'warn')
        return dropTask(src, s, 5)
    end
    if now - t.at > Config[t.kind == 'road' and 'Road' or 'Lift'].Timeout then
        notify(src, 'job_timeout', 'warn')
        return dropTask(src, s, Config.CancelCooldown)
    end
    if t.kind == 'road' and not t.making then
        local pos = posOf(src)
        if pos and flat(pos, Config.Spots[t.spot]) < 250.0 then CreateThread(function() spawnRoad(src, s, t) end) end
    elseif t.veh and (not exists(t.veh) or GetVehicleEngineHealth(t.veh) <= -3900.0) then
        notify(src, 'job_car_lost', 'warn')
        dropTask(src, s, Config.CancelCooldown)
    end
end

local function each(list, fn, now) -- entries can go while this runs
    local keys = {}
    for k in pairs(list) do keys[#keys + 1] = k end
    for _, k in ipairs(keys) do
        if list[k] then
            local ok, err = pcall(fn, k, list[k], now)
            if not ok then print(('^1[rsg-mechanic] %s^0'):format(err)) end
        end
    end
end

CreateThread(function()
    while true do
        Wait(1000)
        local now = os.time()
        each(duty, tickDuty, now)
        each(calls, tickCall, now)
        if now % 5 == 0 and next(calls) then sendAll() end -- a customer's car can be moved
    end
end)

---------------------------------------------------------------- events
AddEventHandler('rsg-core:server:jobChanged', function(src, job)
    if duty[src] and (not job or job.name ~= Config.Job) then endDuty(src, 'end_job') end
end)

local function gone(src)
    endDuty(src, 'logout', true)
    if calls[src] then
        local mechanic = calls[src].mechanic
        closeCall(src)
        if mechanic then notify(mechanic, 'call_gone', 'warn') end
    end
    offers[src], plateAt[src] = nil, nil
    for customer, o in pairs(offers) do if o.mechanic == src then closeOffer(customer) end end
    busy[src], startedAt[src], vehicleAt[src], calledAt[src], liftAt[src], rides[src] = nil, nil, nil, nil, nil, nil
end
AddEventHandler('rsg-core:server:playerUnloaded', gone)
AddEventHandler('playerDropped', function() gone(source) end)
AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for _, s in pairs(duty) do
        remove(s.veh)
        if s.task and serverCar(s.task) then remove(s.task.veh) end
    end
end)

exports('IsOnDuty', function(src) return duty[tonumber(src)] ~= nil end)
exports('GetMechanics', function()
    local out = {}
    for src in pairs(duty) do if available(src) then out[#out + 1] = src end end
    return out
end)

-- For server/toolbox.lua.
Server = { calls = calls, fail = fail, notify = notify, log = log, held = held, damageOf = damageOf, fixCar = fixCar, guarded = guarded }
