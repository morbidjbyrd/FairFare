-- Module: Portals.Core
-- Purpose: (FairFare 2.1.0) Mage portals, everything but the screen: a Mage offers the city portals they know for a fee, a rider asks one of
--   them for a portal, the Mage says yes and invites the rider, and both sides follow it until the rider has arrived. New in FairFare;
--   Wuber has nothing like it. Wuber and FairFare 2.0.0 and older do not know the message kind MP and drop it unread (W.Decode).
-- API: W.Portals, P.CITIES, P.K, P.CityName, P.Cities, P.IsMage, P.Known, P.Runes, P.Fee, P.SetFee, P.Offering, P.SetOffering, P.Pause,
--   P.MagesFor, P.Ask, P.Looking, P.Live, P.Order, P.Why, P.Place, P.Cancel, P.Dismiss, P.Requests, P.Accept, P.Decline, P.Stop, P.InviteRider, P.Unheard
-- Uses: Net.Base
-- Later: Net.Beacons (claimType, fromMyServer), UI.Kit (toasts), UI.Window, UI.Portals.Tab (the screen)
-- Events: listens login, On UNIT_SPELLCAST_SUCCEEDED, On SPELLS_CHANGED, On GROUP_ROSTER_UPDATE, On PLAYER_LOGOUT, On PLAYER_ENTERING_WORLD;
--   fires PORTALS (what)
-- Standalone: no
--
-- The wire, kind MP (the first field after the protocol is "p1"; an unknown letter or a field out of range is dropped):
--   over the faction's hidden channel, or by whisper:
--     b  on (1|0), faction (H|A), zone map id, cities (letters of CITIES), fee (copper), realm claim     the Mage's offer, once a minute
--     a  faction                                                                            a rider's "any Mages?", at most once a minute
--   by whisper only:
--     o  id, city, fee, zone map id        rider: a portal to there, at the fee that was shown
--     y  id                                Mage: yes
--     n  id, why (b busy, d declined, c not offering, p the fee has changed, t no answer in time)
--     x  id                                either side: cancelled
--     r  id                                Mage: the portal is open (sent when the game says the spell was cast)
--     d  id                                rider: arrived
-- No name is in any message: the sender is who the game says. Nothing is posted in any chat, and no gold is moved by the addon.
-- Saved: for each character portalFee (copper, when it is not the default) and, through a /reload only, portalsOn.
local _, W = ...
local Mod = W.Module("Portals.Core", { "Net.Base" })
local P = Mod
W.Portals = P
local BaseMod = W.Mod("Net.Base")

local K = {
	BEACON_EVERY = 60,   -- s between two offers of a Mage on the channel
	RETRY = 12,          -- ... tried again this soon when the channel did not take it
	TTL = 150,           -- s a Mage stays listed after their last word (as a driver)
	MAX_MAGES = 50,
	ASK_EVERY = 60,      -- s between two "any Mages?" of a rider
	ASK_TRY = 20,        -- s it is tried while the channel is being joined
	ASK_ANSWER = 4,      -- s until the page says that nobody offers
	ANSWER_GAP = 15,     -- s: a Mage heard on the channel this lately answers an ask by whisper, else over the channel
	WHISPER_GAP = 15,    -- s between two whispered answers to the same rider
	ANSWER_WAIT = 60,    -- s a Mage has to answer a rider
	KEEP = 900,          -- s an accepted portal is kept at most
	OPEN = 60,           -- s a portal stands open
	WAITING = 4,         -- riders who may wait on one Mage
	ORDERS = 4, ORDERS_IN = 600, -- a rider asks at most so many times in so many seconds
	DEFAULT_FEE = 10000, MAX_FEE = 9999999,
	RUNE = 17032,        -- Rune of Portals
	RESUME = 3,          -- s after a /reload until a Mage's offer goes on
}
P.K = K

-- the portals of the game: letter on the wire, spell, the city's map, side
P.CITIES = {
	{ id = "S", spell = 10059, map = 1453, side = "A", name = "Stormwind" },
	{ id = "I", spell = 11416, map = 1455, side = "A", name = "Ironforge" },
	{ id = "D", spell = 11419, map = 1457, side = "A", name = "Darnassus" },
	{ id = "O", spell = 11417, map = 1454, side = "H", name = "Orgrimmar" },
	{ id = "U", spell = 11418, map = 1458, side = "H", name = "Undercity" },
	{ id = "T", spell = 11420, map = 1456, side = "H", name = "Thunder Bluff" },
}
local CITY, BY_SPELL = {}, {}
for _, c in ipairs(P.CITIES) do CITY[c.id], BY_SPELL[c.spell] = c, c end

local offering, nextAt, saidAt, paused = false, nil, nil, false -- the Mage's side
local startedAt = nil
local mages, strangersTold = {}, {} -- rider: key -> { key, name, addr, map, cities, fee, at }; Mage: key -> when a whispered answer went
local order = nil                   -- rider: the one order
local requests = {}                 -- Mage: in the order they came
local askAt, askTry, lookUntil = nil, nil, nil
local placedAt = {}
local known = nil                   -- letters of the portals this Mage knows (nil: look again)

local function clock() return W.Num(GetTime and GetTime()) or 0 end
local function fire(what) W.Fire("PORTALS", what) end
local function char()
	local ok, c = pcall(W.Char)
	return ok and type(c) == "table" and c or nil
end
local function myMap()
	local ok, m = pcall(W.MyPosition)
	m = ok and W.Plain(m) or nil
	return type(m) == "number" and m >= 1 and m <= 99999 and math.floor(m) or nil
end
P.MyMap = myMap

-- a map's name in the game's own language, or nil
function P.ZoneName(map)
	local cm = W.Plain(rawget(_G, "C_Map"))
	local f = type(cm) == "table" and W.Plain(cm.GetMapInfo) or nil
	if type(f) ~= "function" or not map then return nil end
	local ok, info = pcall(f, map)
	info = ok and W.Plain(info) or nil
	local name = type(info) == "table" and W.Plain(info.name) or nil
	return type(name) == "string" and name ~= "" and name or nil
end
function P.CityName(id)
	local c = CITY[id]
	return c and (P.ZoneName(c.map) or c.name) or "?"
end
-- the cities of this player's side
function P.Cities()
	local out, side = {}, W.Faction()
	for _, c in ipairs(P.CITIES) do if c.side == side then out[#out + 1] = c end end
	return out
end

---------------------------------------------------------------------------
-- What this Mage has
---------------------------------------------------------------------------
function P.IsMage()
	if type(UnitClass) ~= "function" then return false end
	local ok, _, cls = pcall(UnitClass, "player")
	return ok and W.Plain(cls) == "MAGE"
end

local function knows(spell)
	local f = W.Plain(rawget(_G, "IsPlayerSpell")) or W.Plain(rawget(_G, "IsSpellKnown"))
	if type(f) ~= "function" then return false end
	local ok, yes = pcall(f, spell)
	return ok and W.Plain(yes) == true
end

-- the letters of the portals this character can cast ("" for everybody else)
function P.Known()
	if known then return known end
	if not P.IsMage() then return "" end
	local s = ""
	for _, c in ipairs(P.Cities()) do if knows(c.spell) then s = s .. c.id end end
	if s ~= "" then known = s end -- (an empty spellbook may still be loading)
	return s
end

-- how many Runes of Portals are in the bags, or nil
function P.Runes()
	local ci = W.Plain(rawget(_G, "C_Item"))
	local f = type(ci) == "table" and W.Plain(ci.GetItemCount) or W.Plain(rawget(_G, "GetItemCount"))
	if type(f) ~= "function" then return nil end
	local ok, n = pcall(f, K.RUNE)
	return ok and W.Num(n) or nil
end

function P.Fee()
	local c = char()
	local f = c and tonumber(W.Plain(c.portalFee))
	return f and f >= 1 and f <= K.MAX_FEE and math.floor(f) or K.DEFAULT_FEE
end
function P.SetFee(copper)
	copper = tonumber(copper)
	local c = char()
	if not (c and copper and copper >= 1 and copper <= K.MAX_FEE) then return false end
	copper = math.floor(copper)
	if copper == P.Fee() then return true end
	c.portalFee = copper ~= K.DEFAULT_FEE and copper or nil
	nextAt = nil
	fire("mage")
	return true
end

---------------------------------------------------------------------------
-- The wire
---------------------------------------------------------------------------
local function send(target, ...) return W.SendTo(target, "MP", "p1", ...) == true end
local function shout(...) return W.SendChannel("MP", "p1", ...) == true end
local function int(v, lo, hi)
	v = W.Plain(v)
	if type(v) ~= "string" or #v > 9 or not v:match("^%d+$") then return nil end
	local n = tonumber(v)
	return n >= lo and n <= hi and n or nil
end

-- Away, or inside a dungeon, raid or battleground: nobody can come to this Mage, so riders do not see the offer meanwhile
function P.Pause()
	if W.InInstance() then return "instance" end
	local f = W.Plain(rawget(_G, "UnitIsAFK"))
	local ok, away = pcall(type(f) == "function" and f or type, "player")
	return ok and W.Plain(away) == true and "away" or nil
end

local function offerFields(on)
	return "b", on and "1" or "0", W.Faction(), string.format("%d", myMap() or 0), P.Known(), string.format("%d", P.Fee()), W.RealmClaimTag() or "-"
end
local function sayOffer(on)
	local ok = shout(offerFields(on))
	if ok and on then saidAt = clock() end
	return ok
end

local function tickMage()
	if not offering then return end
	local why = P.Pause()
	if why then
		if not paused then
			paused = true
			if saidAt then sayOffer(false) end
			nextAt = nil
			fire("mage")
		end
		return
	end
	if paused then
		paused, nextAt = false, nil
		fire("mage")
	end
	local t = clock()
	if nextAt and t < nextAt then return end
	local had = saidAt
	nextAt = t + (sayOffer(true) and K.BEACON_EVERY or K.RETRY)
	if not had and saidAt then fire("mage") end
end

function P.Offering() return offering end
-- P.Unheard() -> true while an offer has not got onto the channel for a while
function P.Unheard()
	return offering and not paused and clock() - math.max(startedAt or 0, saidAt or 0) > 2 * K.BEACON_EVERY or false
end

-- P.SetOffering(on) -> true, or false and why: "class", "spell", "combat"
function P.SetOffering(on)
	if not on then
		if not offering then return true end
		offering, nextAt, paused = false, nil, false
		if saidAt then sayOffer(false) end
		saidAt = nil
		for i = #requests, 1, -1 do
			if requests[i].state == "waiting" then
				send(requests[i].addr, "n", requests[i].id, "c")
				table.remove(requests, i)
			end
		end
		fire("mage")
		return true
	end
	if offering then return true end
	local no = not P.IsMage() and "class" or P.Known() == "" and "spell" or W.InCombat() and "combat" or nil
	if no then return false, no end
	offering, nextAt, saidAt, startedAt = true, nil, nil, clock()
	tickMage()
	fire("mage")
	return true
end

---------------------------------------------------------------------------
-- The rider: who offers what
---------------------------------------------------------------------------
local function prune()
	local t, gone = clock(), false
	for k, m in pairs(mages) do
		if t - m.at > K.TTL then mages[k], gone = nil, true end
	end
	return gone
end

local function heardOffer(f, from, chan, viaComm)
	local on, side, map, cities, fee, claim = f[3], f[4], int(f[5], 0, 99999), W.Plain(f[6]), int(f[7], 1, K.MAX_FEE), W.Plain(f[8])
	if on ~= "1" and on ~= "0" or side ~= W.Faction() or viaComm then return end
	if select(2, W.Mod("Net.Beacons").claimType(claim)) then return end -- (plays on another realm type: no whisper gets there)
	if on == "0" then
		if mages[from.key] then
			mages[from.key] = nil
			fire("mages")
		end
		return
	end
	if not (map and fee) or type(cities) ~= "string" or #cities > 6 then return end
	local clean = ""
	for _, c in ipairs(P.Cities()) do if cities:find(c.id, 1, true) then clean = clean .. c.id end end
	if clean == "" then return end
	if not mages[from.key] then
		prune()
		local n = 0
		for _ in pairs(mages) do n = n + 1 end
		if n >= K.MAX_MAGES then return end
	end
	mages[from.key] = { key = from.key, name = from.name, addr = from.addr, map = map > 0 and map or nil, cities = clean, fee = fee, at = clock(),
		said = chan == "CHANNEL" and clock() or nil }
	fire("mages")
end

local function byPlaceThenFee(a, b)
	if a.here ~= b.here then return a.here end
	if a.fee ~= b.fee then return a.fee < b.fee end
	return a.key < b.key
end
-- P.MagesFor(city) -> those who offer that portal: in this player's zone first, then the lowest fee
function P.MagesFor(city)
	prune()
	local out, here = {}, myMap()
	for _, m in pairs(mages) do
		if m.cities:find(city, 1, true) and not (W.IsHidden and W.IsHidden(m.key)) then
			out[#out + 1] = { key = m.key, name = m.name, map = m.map, fee = m.fee, here = m.map ~= nil and m.map == here }
		end
	end
	table.sort(out, byPlaceThenFee)
	return out
end

-- P.Ask(): "any Mages?" on the channel, once a minute at most; while the channel is being joined it is tried for a while
local function askNow()
	local side = W.Faction()
	if side ~= "H" and side ~= "A" then return false end
	if not shout("a", side) then return false end
	askAt, askTry = clock(), nil
	lookUntil = askAt + K.ASK_ANSWER
	W.After(K.ASK_ANSWER + 0.1, function() fire("looked") end)
	return true
end
function P.Ask()
	if askAt and clock() - askAt < K.ASK_EVERY or P.Known() ~= "" or W.InInstance() then return false end
	if askNow() then return true end
	if not askTry then
		askTry = clock() + K.ASK_TRY
		lookUntil = askTry
	end
	return false
end
function P.Looking() return lookUntil ~= nil and clock() < lookUntil end

-- the Mage: a rider asks who offers. Over the channel for all to hear, or by whisper when this or another Mage's word has just gone there
local function heardAsk(f, from, viaComm)
	if f[3] ~= W.Faction() or not offering or paused or viaComm then return end
	W.After(0.2 + math.random() * 1.5, function()
		if not offering or paused then return end
		local t = clock()
		local lately = saidAt and t - saidAt < K.ANSWER_GAP
		for _, m in pairs(mages) do if m.said and t - m.said < 3 then lately = true end end
		if not lately and sayOffer(true) then
			nextAt = t + K.BEACON_EVERY
		elseif t - (strangersTold[from.key] or -K.WHISPER_GAP) >= K.WHISPER_GAP then
			strangersTold[from.key] = t
			send(from.addr, offerFields(true))
		end
	end)
end

---------------------------------------------------------------------------
-- The rider's order: waiting -> accepted -> open -> arrived; or ended (why)
---------------------------------------------------------------------------
local function live(o) return o ~= nil and (o.state == "waiting" or o.state == "accepted" or o.state == "open") end
P.Live = live
function P.Order() return order end

local function toast(text, kind)
	local UI = W.UI
	if type(UI) ~= "table" or type(UI.Toast) ~= "function" then return end
	W.Safe("portals toast", UI.Toast, text, kind, function() UI.Show("Portals") end)
end
local function shown(name) return W.ShowName(name) end

local function setOrder(state, why)
	order.state, order.why, order.at = state, why, clock()
	W.Log("portal.order", why and state .. "-" .. why or state, order.key)
	fire("order")
end

-- P.Why(key) -> why no portal can be ordered now, or nil: "live", "ride", "group", "combat", "instance", "often"
function P.Why(key)
	if live(order) then return "live" end
	if W.RideActive and W.RideActive() then return "ride" end
	if W.InCombat() then return "combat" end
	if W.InInstance() then return "instance" end
	if W.InGroup() and not (key and W.InGroupWith(key)) then return "group" end
	local t, n = clock(), 0
	for i = #placedAt, 1, -1 do
		if t - placedAt[i] > K.ORDERS_IN then table.remove(placedAt, i) else n = n + 1 end
	end
	if n >= K.ORDERS then return "often" end
	return nil
end

-- P.Place(key, city, fee) -> true, or false and why. fee: the one the player saw on the button
function P.Place(key, city, fee)
	local no = P.Why(key)
	if no then return false, no end
	prune()
	local m = mages[key]
	if not (m and CITY[city] and m.cities:find(city, 1, true)) then return false, "gone" end
	if m.fee ~= fee then return false, "changed" end
	local map = myMap()
	if map == CITY[city].map then return false, "there" end
	local id = W.NewRideId()
	if not send(m.addr, "o", id, city, string.format("%d", fee), string.format("%d", map or 0)) then return false, "send" end
	placedAt[#placedAt + 1] = clock()
	order = { id = id, key = key, name = m.name, addr = m.addr, city = city, fee = fee, map = m.map, from = map, placed = clock() }
	setOrder("waiting")
	return true
end

function P.Cancel()
	if not live(order) then return false end
	send(order.addr, "x", order.id)
	setOrder("ended", "me")
	return true
end
-- an order that is over is put away
function P.Dismiss()
	if order and not live(order) then
		order = nil
		fire("order")
	end
end

local function tickRider()
	if askTry and (clock() >= askTry or not (W.UI and W.UI.IsShown and W.UI.IsShown()) or askNow()) then
		if askTry then lookUntil = nil end
		askTry = nil
		fire("looked")
	end
	if prune() then fire("mages") end
	local o = order
	if not live(o) then return end
	local t = clock()
	if o.state == "waiting" then
		if BaseMod.away and BaseMod.away(o.key, t) then -- ("No player named": logged off)
			mages[o.key] = nil
			return setOrder("ended", "gone")
		end
		if t - o.placed >= K.ANSWER_WAIT + 5 then
			send(o.addr, "x", o.id)
			return setOrder("ended", "silent")
		end
		return
	end
	if o.state == "open" and myMap() == CITY[o.city].map then
		send(o.addr, "d", o.id)
		toast(W.Lf("Welcome to %s!", P.CityName(o.city)), "yes")
		return setOrder("arrived")
	end
	if o.state == "open" and not o.shut and t - o.at > K.OPEN then
		o.shut = true
		fire("order")
	end
	if t - o.placed > K.KEEP then
		send(o.addr, "x", o.id)
		setOrder("ended", "late")
	end
end

local NO = { b = "busy", d = "declined", c = "closed", p = "changed", t = "silent" }
-- what the Mage of this order says; anybody else is not heard
local function heardAnswer(sub, f, from)
	local o = order
	if not live(o) or o.key ~= from.key or W.Plain(f[3]) ~= o.id then return end
	if sub == "y" and o.state == "waiting" then
		setOrder("accepted")
		toast(W.Lf("%s will make your portal.", shown(o.name)), "yes")
	elseif sub == "n" and o.state == "waiting" then
		if f[4] == "c" or f[4] == "p" then mages[o.key] = nil end -- (their next offer says what is true now)
		setOrder("ended", NO[f[4]] or "declined")
		toast(W.Lf("%s can't make your portal.", shown(o.name)), "warn")
	elseif sub == "r" and (o.state == "accepted" or o.state == "open") then
		o.shut = nil
		setOrder("open")
		toast(W.Lf("Your portal to %s is open. Click it!", P.CityName(o.city)), "summon")
	end
end

---------------------------------------------------------------------------
-- The Mage's requests: waiting -> accepted -> open (cast); gone when it is over
---------------------------------------------------------------------------
function P.Requests() return requests end
local function find(id, key)
	for i, r in ipairs(requests) do if r.id == id and (not key or r.key == key) then return r, i end end
end
local function dropRequest(r)
	local _, i = find(r.id, r.key)
	if i then table.remove(requests, i) end
	fire("requests")
end

local function heardOrder(f, from)
	local id, city, fee, map = W.Plain(f[3]), W.Plain(f[4]), int(f[5], 1, K.MAX_FEE), int(f[6], 0, 99999)
	if type(id) ~= "string" or not id:match("^%a%a%a%a%a%a$") or not CITY[city] or not fee or not map then return end
	for _, r in ipairs(requests) do
		if r.key == from.key then -- (one at a time: a new request takes the place of an older one without an answer)
			if r.id == id then return end
			if r.state ~= "waiting" then return send(from.addr, "n", id, "b") end
			dropRequest(r)
			break
		end
	end
	local waiting = 0
	for _, r in ipairs(requests) do if r.state == "waiting" then waiting = waiting + 1 end end
	local no = (not offering or paused or not P.Known():find(city, 1, true)) and "c" or fee ~= P.Fee() and "p" or waiting >= K.WAITING and "b" or nil
	if no then return send(from.addr, "n", id, no) end
	requests[#requests + 1] = { id = id, key = from.key, name = from.name, addr = from.addr, city = city, fee = fee, map = map > 0 and map or nil,
		state = "waiting", at = clock() }
	fire("requests")
	toast(W.Lf("%1$s wants a portal to %2$s for %3$s.", shown(from.name), P.CityName(city), W.MoneyShown(fee)), "request")
end

-- P.InviteRider(id) -> true when the game took the invite; else false and why: "gone", "grouped", "combat", "leader", "refused"
function P.InviteRider(id)
	local r = find(id)
	if not r or r.state == "waiting" then return false, "gone" end
	if W.InGroupWith(r.key) then return false, "grouped" end
	if W.InCombat() then return false, "combat" end
	local lead = W.Plain(rawget(_G, "UnitIsGroupLeader"))
	if W.InGroup() and type(lead) == "function" then
		local ok, yes = pcall(lead, "player")
		if ok and W.Plain(yes) == false then return false, "leader" end
	end
	local ok, sent = W.Try("invite", W.Invite, r.name)
	if ok and sent then return true end
	return false, "refused"
end
function P.Accept(id)
	local r = find(id)
	if not r or r.state ~= "waiting" then return false, "gone" end
	if not send(r.addr, "y", r.id) then return false, "send" end
	r.state, r.at = "accepted", clock()
	local ok, why = P.InviteRider(id)
	r.invite = ok and "sent" or why
	fire("requests")
	return true
end
function P.Decline(id)
	local r = find(id)
	if not r or r.state ~= "waiting" then return false, "gone" end
	send(r.addr, "n", r.id, "d")
	dropRequest(r)
	return true
end
-- an accepted one is over: done (the portal was cast), or cancelled
function P.Stop(id)
	local r = find(id)
	if not r or r.state == "waiting" then return false, "gone" end
	if r.state == "accepted" then send(r.addr, "x", r.id) end
	dropRequest(r)
	return true
end

local function heardCancel(f, from)
	local id = W.Plain(f[3])
	local r = find(id, from.key)
	if r then
		if r.state ~= "waiting" then toast(W.Lf("%s cancelled the portal.", shown(r.name)), "warn") end
		return dropRequest(r)
	end
	local o = order
	if live(o) and o.key == from.key and o.id == id then
		setOrder("ended", "mage")
		toast(W.Lf("%s cancelled the portal.", shown(o.name)), "warn")
	end
end

local function tickRequests()
	local t = clock()
	for i = #requests, 1, -1 do
		local r = requests[i]
		if r.state == "waiting" and t - r.at >= K.ANSWER_WAIT then
			send(r.addr, "n", r.id, "t")
			dropRequest(r)
		elseif r.state ~= "waiting" and t - r.at > K.KEEP then
			dropRequest(r)
		end
	end
end

-- the game says that this Mage's portal stands: every rider who waits for that city is told
W.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spell)
	if #requests == 0 or W.Plain(unit) ~= "player" then return end
	local c = BY_SPELL[W.Plain(spell) or 0]
	if not c then return end
	for _, r in ipairs(requests) do
		if r.city == c.id and r.state ~= "waiting" then
			r.state, r.at = "open", clock()
			send(r.addr, "r", r.id)
		end
	end
	fire("requests")
end)

---------------------------------------------------------------------------
-- Hearing
---------------------------------------------------------------------------
local function heard(addr, name, key, f, chan, viaComm)
	if W.Plain(f[1]) ~= "p1" then return end
	local sub, from = W.Plain(f[2]), { key = key, name = name, addr = addr }
	if sub == "b" then return heardOffer(f, from, chan, viaComm) end
	if sub == "a" then return heardAsk(f, from, viaComm) end
	if chan ~= "WHISPER" then return end
	if sub == "o" then heardOrder(f, from)
	elseif sub == "x" then heardCancel(f, from)
	elseif sub == "d" then
		local r = find(W.Plain(f[3]), key)
		if r and r.state == "open" then dropRequest(r) end
	elseif sub == "y" or sub == "n" or sub == "r" then heardAnswer(sub, f, from) end
end
Mod.heard = heard

W.On("SPELLS_CHANGED", function()
	local was = known
	known = nil
	if P.IsMage() and P.Known() ~= (was or "") then
		nextAt = nil
		fire("mage")
	end
end)
W.On("GROUP_ROSTER_UPDATE", function() if #requests > 0 or order then fire("group") end end)
W.On("PLAYER_LOGOUT", function()
	local c = char()
	if c then c.portalsOn = offering or c.portalsOn end
end)
local function resume()
	local c = char()
	if not (c and c.portalsOn) then return end
	if W.InCombat() then return W.AfterCombat(resume) end
	c.portalsOn = nil
	P.SetOffering(true)
end
W.On("PLAYER_ENTERING_WORLD", function(isLogin, isReload)
	local c = (isLogin or isReload) and char() or nil
	if not (c and c.portalsOn) then return end
	if isReload then W.After(K.RESUME, function() W.Safe("portals go on", resume) end) else c.portalsOn = nil end
end)

W.OnLogin(function()
	W.NetKind("MP", { channel = true, whisperToo = true }, function(...) W.Safe("portals heard", heard, ...) end)
	W.Every(1, function()
		W.Safe("portals mage", tickMage)
		W.Safe("portals requests", tickRequests)
		W.Safe("portals rider", tickRider)
	end)
end)
