-- Module: UI.Portals.Tab
-- Purpose: (FairFare 2.1.0) The Portals tab. A rider picks a city and sees the Mages who offer that portal, those in the same zone first and then
--   the lowest fee; an order on its way takes the list's place. A Mage who knows a portal sees their own side: on and off, the fee, and the
--   riders who ask.
-- API: Mod.Data, Mod.Acts, Mod.page; the tab "Portals"
-- Uses: Portals.Core
-- Later: UI.Kit, UI.Window
-- Events: listens Listen PORTALS, RIDE, login, On PLAYER_REGEN_ENABLED, On ZONE_CHANGED_NEW_AREA; fires (none)
-- Standalone: no
local _, W = ...
local Mod = W.Module("UI.Portals.Tab", { "Portals.Core" })
local P = W.Mod("Portals.Core")
local T, UI = W.Theme, W.UI

local picked = nil -- the city the rider chose (a letter)
local said = nil   -- why the last click did nothing

local WHY = W.LWords(function() return {
	live = W.L["You already have a portal on its way."],
	ride = W.L["Not during a ride"],
	group = W.L["Leave your group first, so the Mage can invite you."],
	combat = W.L["After combat"],
	instance = W.L["Not inside a dungeon, raid or battleground."],
	often = W.L["You've asked a lot. Try again in a few minutes."],
	gone = W.L["That has just changed. Look again."],
	changed = W.L["That has just changed. Look again."],
	there = W.L["You're already there."],
	send = W.L["That didn't get through. Try again."],
	spell = W.L["Learn a portal spell to offer portals."],
	-- why an order ended
	me = W.L["You cancelled the portal."],
	mage = W.L["The Mage cancelled. Pick another one."],
	busy = W.L["The Mage is busy. Pick another one."],
	declined = W.L["The Mage said no. Pick another one."],
	closed = W.L["The Mage has stopped offering portals. Pick another one."],
	silent = W.L["No answer from the Mage. Pick another one."],
	late = W.L["That took too long, so the portal was cancelled."],
} end)
-- what an ended order says for a reason that means something else before one is placed
local ENDED = W.LWords(function() return {
	gone = W.L["The Mage has gone offline. Pick another one."],
	changed = W.L["The Mage's price has changed. Look at the list again."],
} end)

-- [data]
local function placeLine(m)
	local zone = P.ZoneName(m.map)
	return m.here and (zone and W.Lf("%s, where you are", zone) or W.L["In your zone"]) or zone and W.Lf("%s (not near you)", zone)
		or W.L["Somewhere else"]
end

local function requestItem(r)
	local it = { id = r.id, title = W.ShowName(r.name), price = W.MoneyShown(r.fee) }
	it.to = W.Lf("Portal to %s", P.CityName(r.city))
	if r.state == "waiting" then
		local zone = P.ZoneName(r.map)
		it.line = zone and W.Lf("They are in %s.", zone) or nil
		it.yes = { label = W.L["Accept"], act = "accept", arg = r.id }
		it.no = { label = W.L["Decline"], act = "decline", arg = r.id }
		return it
	end
	local with = W.InGroupWith(r.key)
	if r.state == "open" then
		it.line = W.L["Your portal is open."]
		it.no = { label = W.L["Done"], act = "stop", arg = r.id }
		return it
	end
	it.line = with and W.Lf("In your group. Take the fee by trade, then cast Portal: %s.", P.CityName(r.city))
		or r.invite == "leader" and W.L["You don't lead your group, so you can't invite them. Leave it or ask its leader."]
		or r.invite == "sent" and W.L["Invited to your group. Wait for them to join and come to you."]
		or W.L["Invite them to your group: only your group can use the portal."]
	if not with then it.yes = { label = W.L["Invite again"], act = "invite", arg = r.id } end
	it.no = { label = W.L["Cancel"], act = "stop", arg = r.id }
	return it
end

local function mageData(out)
	out.view = "mage"
	local on, pause = P.Offering(), P.Pause()
	out.line = not on and W.L["You set the price, and riders pay you by trade."]
		or pause == "instance" and W.L["Paused: in an instance"] or pause and W.L["Paused while you are Away."]
		or P.Unheard() and W.L["The Journey can't reach its channel, so riders can't see you yet. It keeps trying."]
		or W.L["Riders can see you."]
	out.switch = { label = on and W.L["Stop offering portals"] or W.L["Offer portals"], act = "offering", arg = not on, style = on and "dark" or "primary" }
	local names = {}
	for _, c in ipairs(P.Cities()) do if P.Known():find(c.id, 1, true) then names[#names + 1] = P.CityName(c.id) end end
	out.cities = W.Lf("Your portals: %s", table.concat(names, ", "))
	local runes = P.Runes()
	out.runes = runes and W.Lf("Runes of Portals in your bags: %d", runes) or nil
	out.fee = true
	out.requests = {}
	for _, first in ipairs({ true, false }) do
		for _, r in ipairs(P.Requests()) do
			if (r.state == "waiting") == first then out.requests[#out.requests + 1] = requestItem(r) end
		end
	end
	return out
end

local function orderData(o, out)
	out.view = "order"
	local city, who, fee = P.CityName(o.city), W.ShowName(o.name), W.MoneyShown(o.fee)
	out.title = W.Lf("Portal to %s", city)
	out.stop = { label = W.L["Cancel"], act = "cancel" }
	if o.state == "waiting" then
		out.line = W.Lf("Waiting for %1$s to answer. The price is %2$s.", who, fee)
	elseif o.state == "accepted" then
		local zone = P.ZoneName(o.map)
		if W.InGroupWith(o.key) then
			out.line = zone and o.map ~= P.MyMap() and W.Lf("You're in %1$s's group. Go to them in %2$s and pay %3$s by trade.", who, zone, fee)
				or W.Lf("You're in %1$s's group. Go to them and pay %2$s by trade.", who, fee)
		else
			out.line = W.Lf("%s said yes. Accept their group invite: only their group can use the portal.", who)
		end
	elseif o.shut then
		out.line = W.Lf("The portal has closed. If you missed it, ask %s for another.", who)
		out.stop.label = W.L["Done"]
	else
		out.line = W.L["Your portal is open. Click it before it closes: it lasts about a minute."]
	end
	return out
end

local FIELDS = { "view", "city", "line", "switch", "cities", "runes", "fee", "requests", "title", "stop", "picks", "mages", "empty", "note", "leave" }
function Mod.Data(out)
	out = out or {}
	for _, k in ipairs(FIELDS) do out[k] = nil end
	out.note = said
	local o = P.Order()
	if P.Live(o) then return orderData(o, out) end
	if P.Known() ~= "" then return mageData(out) end
	out.view = "list"
	if o and o.state == "arrived" then
		out.line = W.Lf("You've arrived in %s.", P.CityName(o.city))
		if W.InGroupWith(o.key) then out.leave = { label = W.L["Leave the group"], act = "leave" } end
	elseif o then
		out.line = ENDED[o.why] or WHY[o.why]
	else
		out.line = W.L["Where do you want to go?"]
	end
	local cities, here = P.Cities(), P.MyMap()
	for _, c in ipairs(cities) do if c.id == picked and c.map == here then picked = nil end end
	if not picked then -- (the first city that somebody offers, and never the one the player stands in)
		local first
		for _, c in ipairs(cities) do
			if c.map ~= here then
				first = first or c.id
				if #P.MagesFor(c.id) > 0 then first = c.id break end
			end
		end
		out.city = first
	else
		out.city = picked
	end
	out.picks = {}
	for _, c in ipairs(cities) do -- (not the city the player stands in)
		if c.map ~= here then out.picks[#out.picks + 1] = { label = P.CityName(c.id), act = "pick", arg = c.id, style = c.id == out.city and "violet" or "dark" } end
	end
	out.mages = {}
	if out.city then
		for i, m in ipairs(P.MagesFor(out.city)) do
			local no = P.Why(m.key)
			out.mages[i] = { id = m.key, title = W.ShowName(m.name), who = W.ShowName(m.name), sub = placeLine(m), price = W.MoneyShown(m.fee),
				offer = { label = W.L["Order"], act = "order", arg = { key = m.key, city = out.city, fee = m.fee }, off = no and WHY[no] or nil } }
		end
	end
	if #out.mages == 0 then
		out.empty = P.Looking() and W.L["Looking for Mages..."]
			or W.L["No Mage is offering this right now. Only Mages who use The Journey or FairFare 2.1.0 show up here."]
	end
	return out
end

-- [acts]
local function done(ok, why)
	said = not ok and (WHY[why] or why == "refused" and W.L["The game didn't take the invite. Invite them by hand."] or why == "leader"
		and W.L["You don't lead your group, so you can't invite them. Leave it or ask its leader."]) or nil
	Mod.Redraw()
	return ok, why
end
Mod.Acts = {
	pick = function(id)
		picked = id
		P.Dismiss()
		return done(true)
	end,
	order = function(a) return done(P.Place(a.key, a.city, a.fee)) end,
	cancel = function() return done(P.Cancel()) end,
	leave = function()
		local ok = W.Try("leave", W.LeaveGroup)
		P.Dismiss()
		return done(ok == true, "send")
	end,
	offering = function(on) return done(P.SetOffering(on == true)) end,
	accept = function(id) return done(P.Accept(id)) end,
	decline = function(id) return done(P.Decline(id)) end,
	invite = function(id) return done(P.InviteRider(id)) end,
	stop = function(id) return done(P.Stop(id)) end,
}
local still = UI and UI.Still and UI.Still(Mod) or Mod -- (the second half of a double click never does the same to the next player)

-- [draw]
local function setWords(fs, text)
	fs:SetText(text or "")
	fs:SetShown(text ~= nil and text ~= "")
end

local function requestCard(page)
	local c = page.column
	local f = T.Card(c.body, page.inner, 60, { kind = "raised" })
	local col = T.Column(f, { pad = "pad.card", gap = "gap.usual" })
	f.who = T.Text(col.body, "body", "white", "LEFT", "bold")
	f.fee = T.Text(col.body, "body", "fare", "RIGHT", "bold")
	col:Row({ f.who, f.fee }, { fill = f.who })
	f.to = col:Add(T.Text(col.body, "sub", "white", "LEFT", "medium"), { gap = "gap.small" })
	f.line = col:Add(T.Text(col.body, "sub", "quiet", "LEFT", "regular"), { gap = "gap.small" })
	f.yes, f.no = T.Pill(col.body, " ", "primary", 100, 36), T.Pill(col.body, " ", "dark", 100, 36)
	col:Grid({ f.yes, f.no }, { cols = 2 })
	f.lines = col
	return page.requests:Add(f)
end

local function build(body)
	local page = UI.Page(body, { title = W.L["Mage portals"], root = true, foot = true })
	local c = page.column
	page.inner = W.Mod("UI.Kit").WIN_W - 2 * T.Look("pad.page")
	page.head = c:Add(T.Text(c.body, "body", "white", "LEFT", "bold"))
	page.line = c:Add(T.Text(c.body, "body", "quiet", "LEFT", "regular"), { gap = "gap.usual" })
	page.leave = c:Add(T.Pill(c.body, " ", "dark", 100, 36))
	-- the rider: where to, and who offers it
	page.picks = {}
	for i = 1, 3 do page.picks[i] = T.Pill(c.body, " ", "dark", 96, 36) end
	c:Grid(page.picks, { cols = 3 })
	page.list = c:Add(T.List(c.body, { scroll = false, gap = "gap.small", fields = { "title", "sub", "price", "offer" },
		build = function(parent) return T.ItemRow(parent, { left = "avatar", right = { "price", "button" }, mod = still }) end,
		paint = function(row, item) row:Set(item) end }))
	page.empty = c:Add(T.Text(c.body, "sub", "quiet", "LEFT", "regular"))
	-- the Mage: the riders, and what they offer
	page.holder = c:Add(CreateFrame("Frame", nil, c.body))
	page.holder:SetSize(page.inner, 1)
	page.requests = T.Column(page.holder, { pad = 0, gap = "gap.big" })
	page.cards = {}
	page.feeLabel = T.Text(c.body, "sub", "quiet", "LEFT", "medium")
	page.feeLabel:SetText(W.L["Price for each rider"])
	page.fee = T.Field(c.body, 150, 32, { max = 16, get = function() return W.MoneyShown(P.Fee()) end, onCommit = function(text)
		local copper = W.ParseMoney(text)
		if copper then P.SetFee(copper) end
		Mod.Redraw()
	end })
	c:Row({ page.feeLabel, page.fee }, { fill = page.feeLabel })
	page.cities = c:Add(T.Text(c.body, "sub", "quiet", "LEFT", "regular"))
	page.runes = c:Add(T.Text(c.body, "sub", "quiet", "LEFT", "regular"), { gap = "gap.small" })
	-- the foot
	page.note = c:Foot(T.Text(c.foot, "sub", "warn", "LEFT", "medium"))
	page.main = c:Foot(T.MainButton(c.foot, " "))
	page.stop = c:Foot(T.Pill(c.foot, " ", "dark", 100, 36))
	page.update = function() Mod.Redraw() end
	page.chosen = function() P.Ask() end
	page.frame:HookScript("OnShow", function()
		P.Ask()
		Mod.Redraw()
	end)
	page.frame:HookScript("OnHide", function() said = nil end)
	Mod.page = page
	page:Open()
end

local function draw(page)
	local d = Mod.Data(page.data)
	page.data = d
	setWords(page.head, d.title)
	setWords(page.line, d.line)
	page.leave:Offer(d.leave, Mod)
	for i, b in ipairs(page.picks) do b:Offer(d.picks and d.picks[i], Mod) end
	if still.Drawn then still:Drawn(d.mages or d.requests) end
	page.list:Set(d.mages or {})
	page.list:SetShown(d.mages ~= nil and #d.mages > 0)
	setWords(page.empty, d.empty)
	local list = d.requests or {}
	for i = 1, math.max(#list, #page.cards) do
		local f, it = page.cards[i], list[i]
		if it and not f then
			f = requestCard(page)
			page.cards[i] = f
		end
		if it then
			f.who:SetText(it.title)
			f.fee:SetText(it.price)
			f.to:SetText(it.to)
			setWords(f.line, it.line)
			f.yes:Offer(it.yes, still)
			f.no:Offer(it.no, still)
		end
		f:SetShown(it ~= nil)
	end
	page.holder:SetShown(#list > 0)
	page.feeLabel:SetShown(d.fee == true)
	page.fee:SetShown(d.fee == true)
	if d.fee then page.fee:Sync() end
	setWords(page.cities, d.cities)
	setWords(page.runes, d.runes)
	setWords(page.note, d.note)
	page.main:Offer(d.switch, Mod)
	page.stop:Offer(d.stop, Mod)
	page.column:Layout()
end
function Mod.Redraw()
	local page = Mod.page
	if page and page.frame:IsVisible() then W.Safe("portals page", draw, page) end
end
-- [end]

local function again() Mod.Redraw() end
W.Listen("PORTALS", again)
W.Listen("RIDE", again)
W.On("PLAYER_REGEN_ENABLED", function()
	if said == WHY.combat then said = nil end
	again()
end)
W.On("ZONE_CHANGED_NEW_AREA", function() W.After(0.5, again) end)
if UI and UI.AddTab then W.OnLogin(function() UI.AddTab("Portals", build) end) end
