# rsg-mechanic documentation

> **For FiveM for GTA V Enhanced only.**

## Overview
A mechanic on duty has one job at a time: a player's call, a breakdown on the road, or a workshop car. The server owns the calls and the cars it makes, sets the prices, times the work and moves the money. The clients show it, play the animations and carry out the repair on the car.

## Requirements
rsg-core 2.15.0 (job `mechanic`, Discord channel `mechanic`) and rsg-ipl with its Los Santos Tuners part on. Optional: rsg-phone 1.11.0, rsg-target, rsg-fuel, rsg-economy, rsg-reputation, rsg-inventory, rsg-anticheat, rsg-dealership 1.15.0 (custom number plates).

## Player calls
- The window (phone app, `Config.CallCommand`, or `exports['rsg-mechanic']:Open()`) shows the car the customer sits in, or the nearest damaged one within `CarDistance` metres that nobody else is driving. Cars and motorcycles only. Undamaged and burnt out cars are refused.
- The phone item is needed (`RequireItem`), except at the workshop.
- A call goes to the mechanics on duty who are not down. It closes after `AnswerSeconds` without an answer, or when the car is gone. With no other mechanic on duty, also when the last one leaves, the AI mechanic takes it (with `Ai.Enabled = false` such a call is refused or closed).
- A mechanic who drops the call, goes down, goes off duty, or does not start work within `ArriveSeconds` puts it back to open.
- The customer can cancel, except while the mechanic is doing a step.

### Price
`Price.full` x damage + `Price.tyre` x burst tyres, and at least `Price.min`. Damage is the missing engine, body and tank health together, from 0 to 1. `Price.callOut` is added on the road, not within `Workshop.radius` metres of the garage or inside. rsg-economy's service multiplier and sales tax are applied.
The price is worked out again when the work begins, and the customer pays the lower of the two. The mechanic gets everything except the tax. Ledger reasons: `service:repair` (customer) and `job:mechanic` (mechanic).

### Repair
The bonnet, then each burst tyre, with at most `MaxSteps.road` or `MaxSteps.workshop` steps. After the last step the customer pays and the car is fully repaired. A customer who cannot pay by then is told, and the mechanic can do the last step again or drop the call.

## The AI mechanic
Players see it as the breakdown service. It takes a call `Ai.Delay` seconds after nobody else on duty can. With `Ai.WhenNoAnswer = true` it also comes when mechanics are on duty but do not take the call within `AnswerSeconds`.
- The customer's game makes the truck and the mechanic, on a road `Ai.SpawnDistance` metres away. They park at least `Ai.ParkGap` metres from the car. When the truck is held up or the car is far from a road, they are put close to it. In an interior or another routing bucket the mechanic comes without a truck.
- The mechanic works at the engine and at burst tyres (`Ai.MaxSteps` places at most). The whole car is repaired in any case, including the bent steering of rsg-vehicledamage.
- The price is the normal one times `Ai.PriceFactor`. It is taken when the repair is finished, and is never more than the price shown. The tax goes to the treasury; the rest leaves the economy. Ledger reason: `service:repair`.
- The call closes without payment when the customer goes further than `Ai.MaxAway` metres from the car, or after `Ai.GiveUpSeconds`. The customer can cancel until the work begins.
- A mechanic who comes on duty while it is on its way does not get this call. Its customers cannot go into the workshop.

## Breakdowns
While a mechanic drives the service vehicle with no job, a breakdown is assigned every `Road.Next` seconds. The spots come from the story mode towing script. The car appears once the mechanic is near. The driver stands next to it, and drives off after the repair. Pay: `Road.Pay.base` + `perKm`, times the fare multiplier. Taking a player's call drops a breakdown that was not started yet.

## Workshop cars
Taken inside, next to the lift. The car stands on the lift, or on the floor when the lift is taken. After `Lift.Steps` steps it can be driven out and brought to an owner between `Lift.Distance.min` and `max` metres away. Pay: base + per kilometre, plus `careful` when the car lost no more than `Lift.CarefulDamage` body health on the way.
For `RideBackSeconds` after that the mechanic can be taken back to the workshop door.
The lift is part of the interior and does not move; the game never raises a car on it either.

## Custom number plates
A mechanic on duty looks at a car that stands at the workshop (inside, or within `Workshop.radius` metres of the garage) and chooses **Make a number plate**, or uses `/mechplate` for the nearest car. Only cars from rsg-dealership, also those on hire purchase. The AI mechanic does not make them.
1. The mechanic types the text and sees the plate and the price. The rules for the text are in `Config.Plates` of rsg-dealership: 2 to 8 letters and digits with spaces, not in use by another car, no plates of job vehicles, no blocked words.
2. The owner has to be within `Plates.OwnerDistance` metres of the car. They see the plate and the price in a window and say yes or no within `Plates.OfferSeconds`.
3. The mechanic fits the plate at the back of the car, one step of `StepSeconds`. The owner pays at that moment. Nothing is paid when the car or the owner leaves, the text was taken by somebody else meanwhile, or the plate cannot be saved.

The price is `Plates.Price` with rsg-economy's service multiplier and tax. The mechanic earns `Plates.Share` percent of it; the rest leaves the economy. For their own car a mechanic pays the price without that share and earns nothing. Ledger reasons: `service:plate`, `refund:plate` and `job:mechanic`.
The new plate is for good. Everything saved by plate goes along: the parts and paint of rsg-customs, the trunk and glovebox, and the police watch list. The police can still find the car by its old plate for 30 days.

## The toolbox
An item with which players repair a vehicle they own, without a mechanic (`server/toolbox.lua`, `client/toolbox.lua`). Used from the inventory next to the vehicle.
- It takes the nearest vehicle of the player within reach, a damaged one first. Only vehicles from rsg-dealership have an owner, also those on hire purchase; job vehicles and traffic cannot be repaired with it.
- The work takes `Toolbox.Seconds`. In front of the engine the bonnet opens, anywhere else the player kneels next to the vehicle. X, walking away or falling stops it, and no use is lost.
- The vehicle is repaired completely, as by a mechanic. It must be damaged, stand still, have nobody at the wheel and not be burnt out. While a mechanic is called for it, the toolbox does not work.
- `Toolbox.Uses` repairs per toolbox. What is left is kept in the item's durability (10% per use); one without durability is new. The last use removes it.
- The item is added to rsg-inventory at the start when it is missing (`Toolbox.Definition`: 5,000 g, stack 1). By hand: `rsg-inventory/sql/add-toolbox.sql`. The price ($2,500) is in `Config.Shops.tools` of rsg-inventory, ledger reason `shop:tools`. That is $250 a repair; a mechanic costs $50 to $1,500 plus the call-out.

## The workshop
The inside is the game's auto shop at -1350, 160, -100, shared by everybody (no routing bucket). Mechanics on duty and customers with a call can go in, on foot at the door or by car at the garage. Cuffed or jailed players cannot go in. Everybody can always leave. Vehicles longer than `Workshop.maxLength` do not fit.
rsg-ipl switches on three versions of the car lift at once. This resource keeps `entity_set_car_lift_default`.

## Reputation
Needs rsg-reputation. `Config.Reputation`: 3 points per player's car, 2 per breakdown, 3 per workshop car, 2 per number plate for somebody else's car, in the Citizen track, reason `job_mechanic`. The same customer counts once per `SameCustomerMinutes`. Set it to `false` for none.

## Configuration
`shared/config.lua`:
| Option | Purpose |
|---|---|
| `Job`, `Grade`, `OpenHiring` | Job name in rsg-core, grade for new mechanics, and whether anyone may sign up |
| `DoorDistance`, `UseTarget`, `Command`, `Blip` | The door, rsg-target, the duty command and the map icon |
| `Vehicle`, `VehicleCooldown`, `StartCooldown` | The service vehicle, and seconds between two of them or between going on duty twice |
| `RequireItem`, `Item`, `CallCommand`, `CarDistance`, `CallCooldown` | Calling a mechanic |
| `AcceptCommand`, `AcceptKey`, `DropCommand` | Taking a call and dropping a job. Players can rebind the key |
| `AnswerSeconds`, `ArriveSeconds` | When a call closes or opens again |
| `Price`, `PayFrom`, `PayTo` | See above |
| `Ai` | The AI mechanic, see above |
| `Plates` | Custom number plates, see above. `Grade` is the lowest rank that may make them |
| `Toolbox` | The toolbox, see above |
| `StepSeconds`, `SkillChecks`, `MissSeconds`, `MaxSteps`, `WorkDistance` | The work on a car |
| `Road`, `Lift`, `CancelCooldown`, `MaxSpeed` | Breakdowns and workshop cars |
| `Reputation`, `SameCustomerMinutes`, `PanelPosition` | Reputation and the panel |
| `LogHire`, `LogDuty`, `LogRepair`, `LogAi`, `LogPlates`, `LogToolbox`, `LogJobs` | Discord log switches |

`shared/locations.lua`: the workshop, breakdown spots, owner addresses, cars and people.

## Commands
`/mechduty` goes on duty at the workshop and off duty anywhere. `/mechaccept` (key G) takes the oldest open call; it does nothing while a page such as the phone is open. `/mechplate` makes a number plate for the nearest car. `/mechcancel` drops the job; the next one comes after `CancelCooldown` seconds.
Without rsg-target the E key at the door signs up, goes on duty, or enters the workshop. Another service vehicle can then only be had by going off and on duty.

## Exports
Client: `Open()`, `Close()`, `IsOnDuty()`. Server: `IsOnDuty(src)`, and `GetMechanics()` with the server ids of the mechanics who are available.

## Database
None. Nothing to import; number plates are saved by rsg-dealership. Duty and calls are not kept after a logout or restart.

## Security
Job, duty, position, routing bucket, the car's speed and the time spent are checked on the server for every step. A customer only pays for a price they saw. A job is closed before it is paid, so it cannot be paid twice. Skill checks are for the player only: a miss makes the step longer, and nothing the client says about them changes the pay. Trips faster than `MaxSpeed` are refused and reported to rsg-anticheat (`mechanic_breakdown`, `mechanic_delivery`). Teleports ask rsg-anticheat for grace first.
The AI mechanic is moved by the customer's game. The server checks that its ped stands next to a parked car, times the work, and takes the money before the repair.
A number plate needs the yes of the registered owner, given for that text and price. The server checks the text, the owner, both distances and the time of the work, and pays the money back when the plate could not be saved.
For the toolbox the server asks rsg-dealership who owns the vehicle, times the work, checks everything again at the end and takes the use before the repair.
Damage is what the game of the car's owner reports, as everywhere in the game.

## Notes
- Check in game: the garage door marker and the bays outside, the place next to the lift, the car on the lift, where the mechanic stands at each wheel, the breakdown spots and the owner addresses.
- Languages: en, de, el, es, fr, ja, nl, pl, pt-br, ro.

## Discord log
Uses the shared webhook system of rsg-core, channel `mechanic`. Set `set rsg_webhook_mechanic "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Events: `hire`, `duty`, `repair`, `ai`, `plate`, `toolbox`, `job` (`Config.LogHire`, `LogDuty`, `LogRepair`, `LogAi`, `LogPlates`, `LogToolbox`, `LogJobs`). Use `/webhooktest mechanic` to check it.

## 1.1.0: job centre
With rsg-jobcentre running, signing up sends an application, and finished work counts for the weekly job report. Without it everything works as before. Requires rsg-core 2.16.0.

## 1.2.0: AI mechanic
New: `client/ai.lua`, `Config.Ai`, `Config.LogAi`. Not tested in game. Check how the truck drives and parks, and where the mechanic stands.

## 1.3.0: custom number plates
Mechanics on duty can make a number plate with the text the owner of a car wants. `shared/config.lua` has a new part `Config.Plates` and `Config.LogPlates`. Update together with rsg-dealership 1.15.0, rsg-customs 1.3.2, rsg-inventory 2.21.1, rsg-anpr 1.0.3 and rsg-police 1.8.1. Not tested in game.

## 1.3.1: cuffed players
A cuffed or jailed player cannot go into the workshop or take the ride back to it, which took them away from the police. The server checks this with rsg-police.

## 1.3.2: object gizmo
The accept key does nothing while the player places a prop with rsg-gizmo, which uses the same key.

## 1.4.0: toolbox
Players repair their own vehicle with the item `toolbox`, 10 times. `shared/config.lua` has a new part `Config.Toolbox` and `Config.LogToolbox`. Update together with rsg-inventory 2.28.0. Not tested in game.

## Support
https://buymeacoffee.com/rexshack · https://rexshack.tebex.store
