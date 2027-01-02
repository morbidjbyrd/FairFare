-- Module: Core.SideBySide
-- Purpose: (The Journey, not in Wuber) what happens when Wuber, or this addon under an old name of its own (FairFare, JourneyRides), is
--   switched on too. All answer on the same hidden network under one character's name, so only one may run: this one stands
--   down (Core.Runtime handles no event and no timer) and asks which one to keep. Choosing The Journey switches the others off and,
--   the first time, copies Wuber's settings and history; the player then types /reload (the game lets no addon do that). Nothing
--   is changed without that click, and Wuber's own saved data is only read. Settings under the old names are not copied.
-- API: W.Beside, W.standDown
--
local _, W = ...
local Mod = W.Module("Core.SideBySide", { "Core.Base" })

local ME = W.ADDON
local POPUP = "THEJOURNEY_BESIDE"
local OTHERS = { { name = "FairFare" }, { name = "JourneyRides" }, { name = "Wuber", db = "WuberDB" } }

local function api(name)
	local C = type(C_AddOns) == "table" and C_AddOns or nil
	return C and C[name] or _G[name]
end

-- The others that run in this session (asked at login: every addon that loads with the game has then). -> list | nil
function W.Beside()
	local f = api("IsAddOnLoaded")
	if type(f) ~= "function" then return nil end
	local out
	for _, o in ipairs(OTHERS) do
		local ok, loading = pcall(f, o.name)
		if ok and (loading == true or loading == 1) then
			out = out or {}
			out[#out + 1] = o
		end
	end
	return out
end

local function copy(v, depth)
	if type(v) ~= "table" then return v end
	if depth > 30 then return nil end
	local out = {}
	for k, x in pairs(v) do out[k] = copy(x, depth + 1) end
	return out
end

-- Whether o's saved data is to be copied: only over a copy that was never used.
local function canCopy(o)
	local db = o.db and rawget(_G, o.db)
	return type(db) == "table" and next(db) ~= nil and not (type(TheJourneyDB) == "table" and TheJourneyDB.lived == true)
end

-- The one of the others whose settings are copied -> o | nil
function Mod.Source(list)
	for _, o in ipairs(list or {}) do if canCopy(o) then return o end end
	return nil
end

function Mod.Copy(o)
	if not o or not canCopy(o) then return false end
	local new = copy(rawget(_G, o.db), 0)
	new.newer, new.advertAt, new.lived, new.newsSeen = nil, nil, true, nil
	TheJourneyDB = new
	if W.db then W.db = new end
	return true
end

local function off(name)
	local f = api("DisableAddOn")
	return type(f) == "function" and (pcall(f, name)) or false
end

local function popup(key, def)
	if type(StaticPopupDialogs) ~= "table" or type(StaticPopup_Show) ~= "function" then return false end
	def.timeout, def.whileDead, def.hideOnEscape, def.preferredIndex = 0, true, true, 3
	StaticPopupDialogs[key] = def
	StaticPopup_Show(key)
	return true
end

-- the last step is the player's: the game blocks a reload that an addon asks for
local function sayReload()
	local text = W.L["Almost done: type /reload in chat to finish."]
	W.Print(text)
	C_Timer.After(0.2, function() popup("THEJOURNEY_RELOAD", { text = text, button1 = OKAY or "OK" }) end)
end

function Mod.UseJourney()
	local list = W.Beside() or {}
	for _, o in ipairs(list) do if not off(o.name) then return end end
	Mod.Copy(Mod.Source(list))
	sayReload()
end

function Mod.KeepOther() if off(ME) then sayReload() end end

function Mod.Ask()
	local list = W.Beside()
	if not list then return false end
	local names = {}
	for i, o in ipairs(list) do names[i] = o.name end
	local who, from = table.concat(names, " + "), Mod.Source(list)
	return popup(POPUP, {
		text = from
			and W.Lf("The Journey and %s do the same job, so only one can run at a time. The Journey is standing by.\n\nUse The Journey instead? This copies your settings and history from %s and turns %s off.", who, from.name, who)
			or W.Lf("The Journey and %s do the same job, so only one can run at a time. The Journey is standing by.\n\nUse The Journey instead? This turns %s off.", who, who),
		button1 = W.L["Use The Journey"], button2 = W.Lf("Keep %s", who),
		OnAccept = Mod.UseJourney,
		OnCancel = function(_, _, reason) if reason == "clicked" then Mod.KeepOther() end end,
	})
end

-- a frame of its own: Core.Runtime's hears nothing while The Journey stands down
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
	if not W.Beside() then return end
	W.standDown = true
	if type(SlashCmdList) == "table" then SlashCmdList["THEJOURNEY"] = Mod.Ask end
	C_Timer.After(3, Mod.Ask)
end)
