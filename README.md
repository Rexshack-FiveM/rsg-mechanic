# rsg-mechanic

> **For FiveM for GTA V Enhanced only.** Not tested on a live server.

A mechanic job. Players call a mechanic from their phone and pay for the repair. Between calls there are breakdowns on the road and cars to repair at the workshop, so there is always work.

## For somebody with a damaged car
1. Stand next to your car, open the phone and choose **Mechanic**. You see the damage, the price, and how many mechanics are on duty.
2. Call. A panel shows who is coming and how far away they are.
3. You pay when the repair is finished, from cash or your bank, and never more than the price you saw.

Driving to the workshop in Strawberry saves the call-out fee. Call from there and drive in through the garage door.

With no mechanic on duty, the **breakdown service** (an AI mechanic) comes instead: call in the same way, wait near your car, and it is repaired where it stands for the same price. This works for every car and motorcycle, also police cars and other job vehicles. Settings: `Config.Ai`.

**Custom number plate**: bring your car to the workshop when a mechanic is on duty. They make a plate with the text you want. Your parts, your trunk and your keys stay as they are.

**Toolbox**: buy one at YouTool ($2,500 before the economy's multiplier and tax), stand next to your own damaged vehicle and use it from the inventory. After 20 seconds the vehicle is completely repaired, tyres and steering included. A toolbox is good for 10 repairs; the last one uses it up. X stops the work and costs nothing.

## For mechanics
1. Go to the **workshop** in Strawberry and sign up at the door. This makes mechanic your working job; switch between jobs with `/jobs`.
2. Choose **Go on duty**. A service vehicle appears outside.
3. **Player calls** show on your map. Press **G** to take one and follow the route.
4. **Breakdowns** come by themselves while you drive your service vehicle.
5. **Workshop cars**: go inside through the door and take a customer's car next to the lift. Repair it, drive it out and bring it to its owner. Arrive without damage for a bonus. Afterwards you can be taken back to the workshop.
6. Work on a car at the marker with **E**. Press E again when the line is on the bright part of the bar; a miss costs two seconds.
7. **Number plates**: with a player's car at the workshop and its owner next to it, look at the car and choose **Make a number plate** (or `/mechplate`). Type the text; the owner says yes or no. Fit the plate at the back of the car and you are both done: the owner pays $1,000 and you earn 40% of it.
8. Go off duty at the door, or anywhere with `/mechduty`. `/mechcancel` drops the job you have.

Every job gives Citizen reputation.

## Install
1. Requires rsg-core 2.15.0 or newer (adds the job and the Discord channel) and rsg-ipl (loads the inside of the workshop; no MLO is needed). Add `ensure rsg-mechanic` to server.cfg after rsg-core.
2. Used when they run: rsg-phone 1.11.0 (the Mechanic app), rsg-target, rsg-fuel, rsg-economy, rsg-reputation 1.2.15 (history text), rsg-inventory (the phone item), rsg-anticheat and rsg-dealership 1.15.0 (custom number plates).
3. No database tables. The item `toolbox` is added to rsg-inventory by itself (2.28.0 has it in the shop, with its picture). It needs rsg-dealership, which knows who owns a car.

Settings: `shared/config.lua`; places, cars and people: `shared/locations.lua`. Language: `setr rsg_locale "en"` (en, de, el, es, fr, ja, nl, pl, pt-br, ro).

See DOCS.md for details.

## Discord log
Uses the shared webhook system of rsg-core, channel `mechanic`. Set `set rsg_webhook_mechanic "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Logged: new mechanics (`Config.LogHire`), going off duty with jobs and earnings (`Config.LogDuty`), every player's car repaired (`Config.LogRepair`) or repaired by the AI mechanic (`Config.LogAi`), custom number plates (`Config.LogPlates`), repairs with a toolbox (`Config.LogToolbox`) and, off by default, breakdowns and workshop cars (`Config.LogJobs`).

## 1.1.0: job centre
With rsg-jobcentre running, signing up sends an application, and finished work counts for the weekly job report. Without it everything works as before. Requires rsg-core 2.16.0.

## 1.2.0: AI mechanic
A call without a mechanic on duty is answered by an AI mechanic, who drives to the car and repairs it on the spot. Replace the whole resource; `shared/config.lua` has a new part `Config.Ai`.

## 1.3.0: custom number plates
Mechanics on duty can make a number plate with the text the owner of a car wants. `shared/config.lua` has a new part `Config.Plates` and `Config.LogPlates`. Update together with rsg-dealership 1.15.0, rsg-customs 1.3.2, rsg-inventory 2.21.1, rsg-anpr 1.0.3 and rsg-police 1.8.1. Not tested in game.

## 1.3.1: cuffed players
A cuffed or jailed player cannot go into the workshop or take the ride back to it, which took them away from the police. The server checks this with rsg-police.

## 1.3.2: object gizmo
The accept key does nothing while the player places a prop with rsg-gizmo, which uses the same key.

## 1.4.0: toolbox
Players repair their own vehicle with the item `toolbox`, 10 times. `shared/config.lua` has a new part `Config.Toolbox` and `Config.LogToolbox`. Update together with rsg-inventory 2.28.0. Not tested in game.

## Support
- https://buymeacoffee.com/rexshack
- https://rexshack.tebex.store

## License
Copyright (C) 2026 RexShack. Released under the [GNU General Public License v3.0](LICENSE) (GPLv3).
