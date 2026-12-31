-- Module: Core.SideBySide
-- Purpose: (FairFare, not in Wuber) what happens when Wuber itself is switched on too. Both would answer on the same hidden
--   network under one character's name, so only one may run: FairFare stands down (Core.Runtime handles no event and no timer)
--   and asks which one to keep. Choosing FairFare copies Wuber's settings and history the first time and switches Wuber off; the
--   player then types /reload (the game lets no addon do that). Nothing is changed without that click, and Wuber's own saved data is only read.
-- API: W.BesideWuber, W.standDown
--
local _, W = ...
local Mod = W.Module("Core.SideBySide", { "Core.Base" })

local OTHER, ME = "Wuber", W.ADDON
local POPUP = "FAIRFARE_BESIDE_WUBER"

local function api(name)
	local C = type(C_AddOns) == "table" and C_AddOns or nil
	return C and C[name] or _G[name]
end

-- Wuber was loaded in this session (asked at login: every addon that loads with the game has then).
function W.BesideWuber()
	local f = api("IsAddOnLoaded")
	if type(f) ~= "function" then return false end
	local ok, loading = pcall(f, OTHER)
	return ok and (loading == true or loading == 1)
end

local function copy(v, depth)
	if type(v) ~= "table" then return v end
	if depth > 30 then return nil end
	local out = {}
	for k, x in pairs(v) do out[k] = copy(x, depth + 1) end
	return out
end

-- Whether Wuber's saved data is to be copied: only over a FairFare that was never used.
function Mod.CanCopy()
	return type(WuberDB) == "table" and next(WuberDB) ~= nil and not (type(FairFareDB) == "table" and FairFareDB.lived == true)
end

function Mod.Copy()
	if not Mod.CanCopy() then return false end
	local new = copy(WuberDB, 0)
	new.newer, new.advertAt, new.lived, new.newsSeen = nil, nil, true, nil
	FairFareDB = new
	W.db = new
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
	C_Timer.After(0.2, function() popup("FAIRFARE_RELOAD", { text = text, button1 = OKAY or "OK" }) end)
end

function Mod.UseFairFare()
	if not off(OTHER) then return end
	Mod.Copy()
	sayReload()
end

function Mod.KeepWuber() if off(ME) then sayReload() end end

function Mod.Ask()
	return popup(POPUP, {
		text = Mod.CanCopy()
			and W.L["FairFare and Wuber do the same job, so only one can run at a time. FairFare is standing by.\n\nUse FairFare instead? This copies your Wuber settings and history and turns Wuber off."]
			or W.L["FairFare and Wuber do the same job, so only one can run at a time. FairFare is standing by.\n\nUse FairFare instead? This turns Wuber off."],
		button1 = W.L["Use FairFare"], button2 = W.L["Keep Wuber"],
		OnAccept = Mod.UseFairFare,
		OnCancel = function(_, _, reason) if reason == "clicked" then Mod.KeepWuber() end end,
	})
end

-- a frame of its own: Core.Runtime's hears nothing while FairFare stands down
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
	if not W.BesideWuber() then return end
	W.standDown = true
	if type(SlashCmdList) == "table" then SlashCmdList["FAIRFARE"] = Mod.Ask end
	C_Timer.After(3, Mod.Ask)
end)
