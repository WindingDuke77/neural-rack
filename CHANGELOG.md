# Changelog

## 1.1.0
- 10 new devices: Gateway Plus, Core Router, Switch 16, Switch Pro 48, Aggregation Pro (32x 25G), Edge server, Dense server, AI server (6U, 8 GPUs), NAS Pro (16 bays) and UPS Pro.
- WAN ports can be assigned on the Gateway Pro, Gateway Enterprise (up to 4) and Core Router (up to 6) from the Ports page.
- Saved racks go into the owner's ItemStore inventory when they rejoin, instead of back into the world (`RestoreTo`). Wall ports and antennas are refunded.
- Reputation belongs to the player and is kept when a rack is picked up, destroyed or replaced.
- Crouch+E no longer picks racks up; use Pick up on the Settings page (`StowWithKey` turns the key back on).
- Server builder: fit a part to one slot, every empty slot or all slots at once; slot groups use both columns.
- New toasts and confirm dialog, sharp icons at every size, and no more shrink-and-grow when a page redraws.
- Demo rack laid out like a real rack, with the status screen at eye level.
- The 5G antenna has a dark ballast base and a housing that holds its socket and signal bars; the bars no longer float beside it, and the feed cable runs inside the pole.
- Stat rows use one font size for every value.
- The AI server front has eight GPU sleds with fans and intake grilles.
- Racks and devices that spawn inside a player (a drop next to a wall, a restore where someone stands) let the player walk out instead of flinging them off the map.
- Fixed: cables of a rack dropped from the inventory not showing until the next cable change; drive lights not lining up with their trays; SFP tags covering port numbers.

## 1.0.0
First release.
- Racks (12U, 24U, 42U), 21 devices, servers built from parts, a cable tool with four cable types and 3D plugs.
- Throughput, power, feeds and breakers, UPS, smart PDU, broadband plans, 5G with sky-dependent signal, failover and load balancing.
- Contracts with uptime targets, reputation tiers, demand spikes, part wear, bills with a grace period, and an upgrade advisor.
- Broadcast storms and Spanning Tree, hacking (steal, outage, miner) with victim alerts and blocking, malware scans and firmware.
- Rack upgrades (contract slots, pay, offers, bills) and VIP perks by user group.
- Fiber points placed by admins (shared, 4 ports), with an internet access mode of buy, map or both.
- Racks kept when owners leave or the server restarts. ItemStore pickup.
- An in-game config editor, `!nrack` commands, SAM, ULX and CAMI permissions, a DarkRP job and F4 categories, and Q menu entries.
- Health and destruction: hits land on the device in the U that was hit, damaged gear sparks, devices burst at 0 and racks drop their devices, with paid repairs and an optional destroy reward.
- Sounds for sparks, destruction, collecting, contracts, upgrades and breaker resets, on top of the hum and alarms.
- Workshop content pack support (`WorkshopContent`).
