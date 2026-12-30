-- Module: Net.VersionFit
-- Purpose: leaves out of the rider's lists a driver whose own beacons name no Wuber version although they carry fields only
--   a newer Wuber sends: no release does that. (Modified copy: this was part of Net/Vig.lua; the VIG system that filled
--   the rest of that file is removed, and so is the check on VIG claims.)
-- API: W.LeftOut; Mod.fit (every D that takes a row: Net.Beacons heardBeacon), Mod.tick (Net.Inbox, every second)
-- Internals: misfits, unfit, settle, reset
-- Uses: Net.Base, Net.Beacons
-- Later: Net.Raincheck (ForDriver)
-- Events: listens (none); fires (none); sets Net.Beacons.anyMarked
-- Standalone: no
--
-- Field 11 (the version) empty beside a field 26 or 27 (its number, its place on the channels; both new in 2.6.5). Every
-- release names itself in every D, a fixed text. Only W.Encode could take it out, by cutting every text to nothing: then the
-- state (field 7) is empty too. A version that is strange, cut or unknown is not "none": listed.
-- Left out is a driver whose newest D does not fit when an earlier one did not either: another message by its order number
-- (one without a number: by its text, and the same text again after NETK.FIT_SAME s), NETK.FIT_GAP s or more before, and none
-- that fits in between. Any D that fits, or that leaves a doubt, ends it at once, and so does an error here. Only the driver's
-- own D counts, under a name that can be nobody else's; not the community's channel, which crosses worlds. My own ride and
-- a raincheck they gave me stay as they are. Nothing is saved, sent or said.

local _, W = ...
local Mod = W.Module("Net.VersionFit", { "Net.Base", "Net.Beacons" })
local BaseMod, BeaconsMod = W.Mod("Net.Base"), W.Mod("Net.Beacons")
local NETK, now = BaseMod.NETK, BaseMod.now

NETK.FIT_GAP = 20         -- seconds between the first D that does not fit and one that counts as the second
NETK.FIT_SAME = 60        -- ... and, for one without an order number, as long as the same text may be the first one repeated
NETK.FIT_KEEP = 700       -- ... and how long the last of them counts (a row lives 660 s at most: it is gone before)

local unfit = {} -- key -> { n (order number), text (instead of one), first, at (when the first and the last one came), out }: only who sent such a D

local function number(v) return v ~= nil and v:find("^%d+$") ~= nil and (W.Int(v) or 0) > 0 end

local function misfits(f)
	-- (more fields than that: newer than this copy)
	return #f <= 34 and f[11] == "" and (f[7] or "") ~= "" and (number(f[26]) or number(f[27]))
end

function Mod.fit(key, addr, f, viaComm)
	local o = unfit[key]
	unfit[key] = nil -- (whatever happens below: listed)
	if not misfits(f) then return end
	if viaComm or not addr:find("^[A-Za-z]+ [A-Za-z]+$") then unfit[key] = o return end -- (perhaps somebody else of that name: no word either way)
	local n, t = number(f[26]) and W.Int(f[26]) or 0, now()
	local text = n == 0 and table.concat(f, "~") or nil
	if not o then
		o = { n = n, text = text, first = t }
	else
		local another = n > o.n
		if text then another = text ~= o.text or t - o.first >= NETK.FIT_SAME end
		if another and t - o.first >= NETK.FIT_GAP then o.out, BeaconsMod.anyMarked = true, true end
	end
	o.at = t
	unfit[key] = o
end

local function leftOut(key)
	local o = unfit[key]
	if not (o and o.out) or now() - o.at > NETK.FIT_KEEP then return false end
	local R = W.Raincheck
	if type(R) ~= "table" or type(R.ForDriver) ~= "function" then return true end
	local fine, theirs = pcall(R.ForDriver, key)
	return fine and theirs == nil
end

-- Whether this driver is left out of what offers drivers to a rider. Asked by W.IsHidden, which every list asks.
function W.LeftOut(key)
	key = W.Key(key)
	if not leftOut(key) then return false end
	local r = W.ride
	return not (type(r) == "table" and W.Key(r.driverKey) == key) -- (my ride goes on as it is until it is cleared)
end

-- The row lies where W.IsHidden says: among the drivers, or aside with the hidden ones.
local function settle(key)
	local from, to = W.hiddenDrivers, W.drivers
	if W.IsHidden(key) then from, to = to, from end
	local d = from[key]
	if not d then return end
	from[key] = nil
	if to == W.hiddenDrivers then to[key] = to[key] or d elseif not to[key] then BeaconsMod.list(key, d) end -- (2.9.15: asked like any other)
	W.DriversChanged()
end

function Mod.tick()
	for key, o in pairs(unfit) do
		if o.out then settle(key) end -- (my ride with them ended, or a raincheck was used)
	end
end

function Mod.unfit() return unfit end
function Mod.reset() unfit = {} end
