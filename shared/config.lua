Config = {}

Config.Job = 'mechanic'    -- job name in rsg-core Config.Jobs
Config.Grade = 0           -- grade a new mechanic gets
Config.OpenHiring = true   -- anyone may sign up at the workshop; false: only staff or a boss can give the job

Config.DoorDistance = 3.0     -- metres from the workshop door
Config.UseTarget = true       -- rsg-target at the door; without it a marker and the E key are used
Config.Command = 'mechduty'   -- goes on duty at the workshop, off duty anywhere (false for none)
Config.Blip = { sprite = 446, colour = 5, scale = 0.8 } -- workshop blip (false for none)

Config.Vehicle = { model = 'utillitruck3', plate = 'MECH', fuel = 100 } -- plate: up to 4 letters, a number is added
Config.VehicleCooldown = 60   -- seconds between two service vehicles for the same mechanic
Config.StartCooldown = 30     -- seconds between going on duty twice

-- Calls from players, made with the Mechanic app on the phone.
Config.RequireItem = true     -- calling needs the phone item (not at the workshop itself)
Config.Item = 'phone'
Config.CallCommand = false    -- a command that opens the window as well, for example 'mechanic'
Config.CarDistance = 15.0     -- metres between the customer and the car they call for
Config.AcceptCommand = 'mechaccept'
Config.AcceptKey = 'G'        -- default key, players can rebind it
Config.DropCommand = 'mechcancel' -- hands a call back or drops the current job (false for none)
Config.AnswerSeconds = 180    -- nobody took the call in this time: it closes
Config.ArriveSeconds = 900    -- the mechanic did not start work in this time: the call opens again
Config.CallCooldown = 30      -- seconds between two calls of the same customer

-- What a customer pays, in dollars, before rsg-economy's service price and tax. The mechanic gets everything except the tax.
Config.Price = {
    min = 50,
    full = 1500,              -- a car damaged to the maximum; less damage costs less
    tyre = 40,                -- per burst tyre
    callOut = 75,             -- added on the road, not at the workshop
}
Config.PayFrom = { 'cash', 'bank' } -- the first one that covers the whole price

-- The AI mechanic (breakdown service). It comes to a caller when no other player is on duty as a mechanic.
Config.Ai = {
    Enabled = true,
    WhenNoAnswer = false,     -- true: it also comes when mechanics are on duty but nobody takes the call within AnswerSeconds
    PriceFactor = 1.0,        -- its price, times the normal price of Config.Price
    Delay = 3,                -- seconds after the call before it is sent
    Vehicle = 'utillitruck3',
    Ped = 's_m_m_autoshop_01',
    SpawnDistance = { min = 120.0, max = 200.0 }, -- the truck appears on a road this far away
    Speed = 20.0,             -- m/s the driver aims for
    DrivingStyle = 786603,    -- normal driving, obeys traffic rules
    ParkGap = 10.0,           -- metres between the truck and the car, at least
    DriveSeconds = 90,        -- not there by then: the truck is put on the road near the car
    StuckSeconds = 20,        -- the same when it stands still this long
    MaxWalk = 70.0,           -- metres the mechanic will walk; further from the road, the mechanic is put next to the car
    WalkSeconds = 25,         -- not at the bonnet or the wheel by then: the mechanic is put there
    IndoorSeconds = 8,        -- wait when no truck can come at all (inside an interior)
    StepSeconds = 8,          -- the bonnet, and every burst tyre
    MaxSteps = 3,
    MinSeconds = 8,           -- the server refuses work sooner than this after the mechanic was sent
    MaxAway = 120.0,          -- metres between the customer and the car; further away the call is closed
    GiveUpSeconds = 300,      -- not finished by then: the call is closed, and nothing is paid
}

-- The work on a car.
Config.StepSeconds = 8        -- one step (bonnet or a wheel)
Config.SkillChecks = 2        -- checks in every step; a miss costs time, nothing else
Config.MissSeconds = 2
Config.MaxSteps = { road = 4, workshop = 2 } -- for a player's car
Config.WorkDistance = 1.6     -- metres from the marker

-- Custom number plates: a mechanic on duty makes one for a car that stands at the workshop, and its owner says yes or no.
-- Needs rsg-dealership 1.15.0; the rules for the text (length, blocked words) are in its Config.Plates. The AI mechanic does not make them.
Config.Plates = {
    Enabled = true,
    Grade = 0,                -- lowest rank of the job that may make them
    Command = 'mechplate',    -- opens the window for the nearest car (false for none); with rsg-target the car itself has the option
    Price = 1000,             -- dollars, before rsg-economy's service price and tax
    Share = 40,               -- percent of the price that the mechanic earns; the rest is for the plate and leaves the economy
                              -- A mechanic's own car costs the price without this part.
    Distance = 8.0,           -- metres between the mechanic and the middle of the car
    OwnerDistance = 15.0,     -- metres between the owner and the car, when asked and when the plate is fitted
    OfferSeconds = 45,        -- the owner answers within this time
    OfferCooldown = 20,       -- seconds before the same mechanic can ask somebody again
    Timeout = 300,            -- seconds to fit the plate
}

-- The toolbox: an item with which players repair their own car, without a mechanic. Needs rsg-inventory and rsg-dealership (it knows the owner).
-- YouTool sells it: the price is in Config.Shops.tools of rsg-inventory.
Config.Toolbox = {
    Enabled = true,
    Item = 'toolbox',
    Uses = 10,                -- repairs before the toolbox is used up and gone
    Seconds = 20,             -- how long one repair takes
    Reach = 1.8,              -- metres between the player and the outside of the car
    Distance = 8.0,           -- the same for the server, which measures to the middle of the car
    -- Added to rsg-inventory when it is missing. Change it later in the admin menu, not here. Weight in grams.
    Definition = { label = 'Toolbox', weight = 5000, stack = 1, description = 'Repairs your own vehicle completely. Good for ten repairs.' },
}

Config.PayTo = 'cash'         -- 'cash' or 'bank'

-- Breakdowns on the road: between calls, while the mechanic drives the service vehicle.
Config.Road = {
    Enabled = true,
    First = 20,               -- seconds after going on duty
    Next = { 20, 45 },        -- seconds between two of them
    Distance = { min = 300.0, max = 3500.0 },
    Timeout = 900,            -- seconds to get there and finish
    WheelChance = 60,         -- percent that a tyre has to be changed too
    LeaveSeconds = 60,        -- the car is removed this long after the customer drives off
    Pay = { base = 45, perKm = 12 }, -- rsg-economy's fare multiplier is applied on top
}

-- Cars at the workshop: repair on the lift, then drive to the owner.
Config.Lift = {
    Enabled = true,
    Cooldown = 60,            -- seconds between two of them
    Steps = 3,
    Timeout = 1500,
    Distance = { min = 800.0, max = 5000.0 },
    DropRadius = 6.0,
    Pay = { base = 60, perKm = 14, careful = 25 },
    CarefulDamage = 20.0,     -- body health the car may lose on the way for the careful bonus
    RideBackSeconds = 60,     -- the mechanic can be taken back to the workshop this long after the delivery (0 for never)
}
Config.CancelCooldown = 60    -- seconds without a new job after dropping one
Config.MaxSpeed = 75.0        -- m/s; anything faster over the whole trip is refused and reported to rsg-anticheat

-- Reputation for honest work (needs rsg-reputation; its daily limits apply). false for none.
Config.Reputation = { track = 'citizen', call = 3, road = 2, lift = 3, plate = 2 }
Config.SameCustomerMinutes = 15 -- the same customer gives reputation once in this time

Config.PanelPosition = 'right' -- the on-screen panel: 'right', 'left', 'top-left' or 'top'

-- Discord log (rsg-core webhook channel "mechanic").
Config.LogHire = true
Config.LogDuty = true     -- one entry when a mechanic goes off duty: jobs and earnings
Config.LogRepair = true   -- one entry for every player's car repaired
Config.LogAi = true       -- one entry for every car repaired by the AI mechanic
Config.LogPlates = true   -- one entry for every custom number plate
Config.LogToolbox = true -- one entry for every car repaired with a toolbox
Config.LogJobs = false    -- one entry for every breakdown and workshop car
