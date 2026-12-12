local _, ns = ...
ns.addon = {}
local Parrot = LibStub("AceAddon-3.0"):NewAddon(ns.addon, "Parrot", "LibSink-2.0")
local L = LibStub("AceLocale-3.0"):GetLocale("Parrot")

local AceConfig = LibStub("AceConfig-3.0")
local AceConfigDialog = LibStub("AceConfigDialog-3.0")

-- Private event dispatcher to isolate Parrot from session-shared AceEvent-3.0 taint
local Events = {}
do
	local frame = CreateFrame("Frame")
	local registry = {}

	frame:SetScript("OnEvent", function(_, event, ...)
		local t = registry[event]
		if not t then return end
		for target, handler in next, t do
			if handler == true then
				target[event](target, event, ...)
			elseif type(handler) == "string" then
				target[handler](target, event, ...)
			else
				handler(event, ...)
			end
		end
	end)

	function Events.RegisterEvent(target, event, handler)
		local t = registry[event]
		if not t then
			t = {}
			registry[event] = t
			pcall(frame.RegisterEvent, frame, event)
		end
		t[target] = handler or true
	end

	function Events.UnregisterEvent(target, event)
		local t = registry[event]
		if not t then return end
		t[target] = nil
		if not next(t) then
			registry[event] = nil
			pcall(frame.UnregisterEvent, frame, event)
		end
	end

	function Events.UnregisterAllEvents(target)
		for event, t in next, registry do
			if t[target] ~= nil then
				t[target] = nil
				if not next(t) then
					registry[event] = nil
					pcall(frame.UnregisterEvent, frame, event)
				end
			end
		end
	end

	function Events.Embed(target)
		target.RegisterEvent = Events.RegisterEvent
		target.UnregisterEvent = Events.UnregisterEvent
		target.UnregisterAllEvents = Events.UnregisterAllEvents
		return target
	end
end
Parrot.Events = Events
Events.Embed(Parrot)

do
	local _NewModule = Parrot.NewModule
	function Parrot:NewModule(name, ...)
		local libs = {}
		local n = 0
		for i = 1, select("#", ...) do
			local lib = select(i, ...)
			if lib ~= "AceEvent-3.0" then
				n = n + 1
				libs[n] = lib
			end
		end
		local mod = Events.Embed(_NewModule(self, name, unpack(libs, 1, n)))
		mod.OnDisable = mod.OnDisable or function(m)
			Events.UnregisterAllEvents(m)
		end
		return mod
	end
end

-- Debug
local debug = function() end
--@debug@
do
	local PARROT_DEBUG_FRAME = _G.ChatFrame4
	local function nilCacheFunc() return nil end
	local function writeFunc(self, msg) PARROT_DEBUG_FRAME:AddMessage(msg) end

	function debug(arg1, ...)
		if type(arg1) == "table" then
			local loadAddOn = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
			local loaded = loadAddOn and loadAddOn("Blizzard_DebugTools")
			if not loaded then
				PARROT_DEBUG_FRAME:AddMessage("|cff00ff00Parrot|r: !!! table-dump skipped")
				return debug(...)
			end

			local context = {
				depth = 2,
				GetTableName = nilCacheFunc,
				GetFunctionName = nilCacheFunc,
				GetUserdataName = nilCacheFunc,
				Write = writeFunc,
			}
			PARROT_DEBUG_FRAME:AddMessage("|cff00ff00Parrot|r: +++ table-dump")
			_G.DevTools_RunDump(arg1, context)
			PARROT_DEBUG_FRAME:AddMessage("|cff00ff00Parrot|r: --- end of table-dump")
			return debug(...)
		else
			local text = strjoin(" ", tostringall(arg1, ...))
			PARROT_DEBUG_FRAME:AddMessage("|cff00ff00Parrot|r: " .. text)
		end
	end
end
--@end-debug@
Parrot.debug = debug

-- Table recycling
local new, del
do
	local pool = setmetatable({}, {__mode = 'kv'})

	function new()
		local t = next(pool)
		if t then
			pool[t] = nil
		else
			t = {}
		end
		return t
	end

	function del(t)
		if not t then
			error(("Bad argument #1 to 'del'. Expected %q, got %q."):format("table", type(t)), 2)
		end
		setmetatable(t, nil)
		wipe(t)
		pool[t] = true
		return nil
	end
end

local function newList(...)
	local t = new()
	for i = 1, select('#', ...) do
		t[i] = select(i, ...)
	end
	return t
end

local function newDict(...)
	local t = new()
	for i = 1, select('#', ...), 2 do
		local k, v = select(i, ...)
		t[k] = v
	end
	return t
end

Parrot.newList = newList
Parrot.newDict = newDict
Parrot.del = del

-- LibDeformat-3.0 replacement
-- This is Jerry's GetPattern function from LibItemBonus-2.0.
local GetPattern
do
	-- This is very much a ripoff of Deformat, simplified in that it does not
	-- handle merged patterns

	local next, ipairs, assert = next, ipairs, assert
	local tconcat = table.concat
	local function donothing() end

	local cache = {}
	local sequences = {
		["%d*d"] = "%%-?%%d+",
		["s"] = ".+",
		["[fg]"] = "%%-?%%d+%%.?%%d*",
		["%%%.%d[fg]"] = "%%-?%%d+%%.?%%d*",
		["c"] = ".",
	}

	local function get_first_pattern(s)
		local first_pos, first_pattern
		for pattern in next, sequences do
			local pos = s:find("%%%%"..pattern)
			if pos and (not first_pos or pos < first_pos) then
				first_pos, first_pattern = pos, pattern
			end
		end
		return first_pattern
	end

	local function get_indexed_pattern(s, i)
		for pattern in next, sequences do
			if s:find("%%%%" .. i .. "%%%$" .. pattern) then
				return pattern
			end
		end
	end

	local function unpattern_unordered(unpattern, f)
		local i = 1
		while true do
			local pattern = get_first_pattern(unpattern)
			if not pattern then return unpattern, i > 1 end

			unpattern = unpattern:gsub("%%%%" .. pattern, "(" .. sequences[pattern] .. ")", 1)
			f[i] = (pattern ~= "c" and pattern ~= "s")
			i = i + 1
		end
	end

	local function unpattern_ordered(unpattern, f)
		local i = 1
		while true do
			local pattern = get_indexed_pattern(unpattern, i)
			if not pattern then return unpattern, i > 1 end

			unpattern = unpattern:gsub("%%%%" .. i .. "%%%$" .. pattern, "(" .. sequences[pattern] .. ")", 1)
			f[i] = (pattern ~= "c" and pattern ~= "s")
			i = i + 1
		end
	end

	function GetPattern(pattern)
		local unpattern, f, matched = '^' .. pattern:gsub("([%(%)%.%*%+%-%[%]%?%^%$%%])", "%%%1") .. '$', {}
		if not pattern:find("%1$", nil, true) then
			unpattern, matched = unpattern_unordered(unpattern, f)
			if not matched then
				return donothing
			else
				local locals, returns = {}, {}
				for index, number in ipairs(f) do
					local l = ("v%d"):format(index)
					locals[index] = l
					if number then
						returns[#returns + 1] = "n("..l..")"
					else
						returns[#returns + 1] = l
					end
				end
				locals = tconcat(locals, ",")
				returns = tconcat(returns, ",")
				local code = ("local m, n = string.match, tonumber return function(s) local %s = m(s, %q) return %s end"):format(locals, unpattern, returns)
				return assert(ns.Compat.LoadChunk(code, "GetPattern"))()
			end
		else
			unpattern, matched = unpattern_ordered(unpattern, f)
			if not matched then
				return donothing
			else
				local i, o = 1, {}
				pattern:gsub("%%(%d)%$", function(w) o[i] = tonumber(w); i = i + 1; end)
				local sorted_locals, returns = {}, {}
				for index, number in ipairs(f) do
					local l = ("v%d"):format(index)
					sorted_locals[index] = ("v%d"):format(o[index])
					if number then
						returns[#returns + 1] = "n("..l..")"
					else
						returns[#returns + 1] = l
					end
				end
				sorted_locals = tconcat(sorted_locals, ",")
				returns = tconcat(returns, ",")
				local code =("local m, n = string.match, tonumber return function(s) local %s = m(s, %q) return %s end"):format(sorted_locals, unpattern, returns)
				return assert(ns.Compat.LoadChunk(code, "GetPattern"))()
			end
		end
	end

	function Parrot.Deformat(text, pattern)
		if not text or not pattern or ns.Compat.IsSecretValue(text) then return nil end
		local func = cache[pattern]
		if not func then
			func = GetPattern(pattern)
			cache[pattern] = func
		end
		return func(text)
	end
end

-- Init
local db = nil
local defaults = {
	profile = {
		gameText = true,
		gameSelf = false,
		gameDamage = false,
		gamePetDamage = false,
		gameHealing = false,
		gameLowHealth = false,
		gameReactives = false,
		uiFontSize = 13,
		lootCoinIcons = true,
		minLootQuality = 0,
		windowPos = {},
		minimap = {
			hide = false,
		},
	}
}

Parrot.errors = {}
function Parrot:SafeCall(where, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		local e = self.errors
		e[#e + 1] = ("|cffff8080%s|r  %s"):format(where, tostring(err))
		if #e > 40 then table.remove(e, 1) end
		if geterrorhandler then
			geterrorhandler()("Parrot Reforged: " .. where .. "\n" .. tostring(err))
		end
	end
	return ok
end

function Parrot:Print(...)
	local n = select("#", ...)
	local msg
	if n <= 1 then
		msg = tostring((...))
	else
		local t = {}
		for i = 1, n do t[i] = tostring(select(i, ...)) end
		msg = table.concat(t, " ")
	end
	if DEFAULT_CHAT_FRAME then
		DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Parrot Reforged|r: " .. msg)
	end
end

function Parrot:TestMessages()
	if not self:IsEnabled() then
		self:Print("Addon is disabled - use /parrot toggle to enable it")
		return
	end
	local fireIcon = ns.Compat.GetSpellTexture(133) or "Interface\\Icons\\Spell_Fire_FlameBolt"
	local critIcon = ns.Compat.GetSpellTexture(11366) or "Interface\\Icons\\Spell_Fire_Fireball02"
	local dotIcon = ns.Compat.GetSpellTexture(589) or "Interface\\Icons\\Spell_Shadow_ShadowWordPain"
	local healIcon = ns.Compat.GetSpellTexture(774) or "Interface\\Icons\\Spell_Nature_Rejuvenation"
	local flashHealIcon = ns.Compat.GetSpellTexture(2061) or "Interface\\Icons\\Spell_Holy_FlashHeal"

	local choices = self:GetScrollAreasChoices()
	local count = 0
	for area in next, choices do
		count = count + 1
		if area == "Incoming" then
			self:ShowMessage("-" .. Parrot:ShortenAmount(8420), area, false, 0.95, 0.25, 0.25, nil, nil, nil, "Interface\\Icons\\Ability_MeleeDamage", {
				amount = 8420, isCrit = false, schoolR = 0.95, schoolG = 0.25, schoolB = 0.25,
			})
			self:ShowMessage("+" .. Parrot:ShortenAmount(51800) .. "!", area, true, 0.30, 1.00, 0.45, nil, nil, nil, flashHealIcon, {
				amount = 51800, isCrit = true, schoolR = 0.30, schoolG = 1.00, schoolB = 0.45,
			})
		elseif area == "Notification" then
			self:ShowMessage("[Hot Streak!]", area, true, 1.00, 0.84, 0.18, nil, nil, nil, critIcon, {
				isTrigger = true, isCrit = true, schoolR = 1.00, schoolG = 0.84, schoolB = 0.18,
			})
		else
			self:ShowMessage(Parrot:ShortenAmount(14650) .. " (x3)", area, false, 0.68, 0.42, 1.00, nil, nil, nil, dotIcon, {
				amount = 14650, isCrit = false, schoolR = 0.68, schoolG = 0.42, schoolB = 1.00,
			})
			self:ShowMessage(Parrot:ShortenAmount(76420) .. "!", area, true, 1.00, 0.85, 0.20, nil, nil, nil, critIcon, {
				amount = 76420, isCrit = true, schoolR = 1.00, schoolG = 0.50, schoolB = 0.12,
			})
		end
	end
	if count == 0 then
		self:ShowMessage("Parrot test", "Notification", false, 1, 1, 1, nil, nil, nil, fireIcon)
	elseif choices["Incoming"] then
		self:ShowMessage("+" .. Parrot:ShortenAmount(16900), "Incoming", false, 0.22, 0.92, 0.38, nil, nil, nil, healIcon, {
			amount = 16900, isCrit = false, schoolR = 0.22, schoolG = 0.92, schoolB = 0.38,
		})
	end
end

function Parrot:OnProfileChanged(event, database)
	db = self.db.profile
	for _, mod in self:IterateModules() do
		if type(mod.OnProfileChanged) == "function" then
			self:SafeCall("module '" .. (mod.moduleName or "?") .. "':OnProfileChanged",
				mod.OnProfileChanged, mod, event, database)
		end
	end
	self:UpdateFCT()

	local LDBIcon = LibStub("LibDBIcon-1.0", true)
	if LDBIcon and LDBIcon:IsRegistered("Parrot") then
		self.db.profile.minimap = self.db.profile.minimap or {}
		LDBIcon:Refresh("Parrot", self.db.profile.minimap)
	end
end

function Parrot:OnInitialize()
	self.db = LibStub("AceDB-3.0"):New("ParrotDB", defaults, true)
	local LibDualSpec = LibStub("LibDualSpec-1.0", true)
	if LibDualSpec then
		LibDualSpec:EnhanceDatabase(self.db, "Parrot")
	end
	db = self.db.profile

	self.db.RegisterCallback(self, "OnProfileChanged", "OnProfileChanged")
	self.db.RegisterCallback(self, "OnProfileCopied", "OnProfileChanged")
	self.db.RegisterCallback(self, "OnProfileReset", "OnProfileChanged")

	self.options = {
		name = "Parrot Reforged",
		desc = L["Floating Combat Text of awesomeness. Caw. It'll eat your crackers."],
		type = "group",
		icon = [[Interface\Icons\Spell_Nature_ForceOfNature]],
		args = {},
	}

	-- stub options table to show in Interface Options
	local options = CopyTable(self.options)
	options.args.load = {
		type = "execute",
		name = L["Load config"],
		desc = L["Load configuration options"],
		func = "ShowConfig",
		handler = self,
	}
	AceConfig:RegisterOptionsTable("Parrot/Blizzard", options)
	AceConfigDialog:AddToBlizOptions("Parrot/Blizzard", "Parrot Reforged")

	SLASH_PARROT1 = "/parrot"
	SLASH_PARROT2 = "/par"
	function SlashCmdList.PARROT(input)
		input = (input or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
		if input == "test" then
			self:TestMessages()
		elseif input == "anchors" or input == "lock" or input == "unlock" or input == "move" then
			local unlocked = self.GetConfigMode and self:GetConfigMode()
			self:SetConfigMode(not unlocked)
		elseif input == "share" or input == "export" or input == "import" then
			self:ShowConfig("sharing")
		elseif input == "toggle" then
			if self:IsEnabled() then self:Disable() else self:Enable() end
			self:Print(self:IsEnabled() and "enabled" or "disabled")
			if ns.ConfigWindow and ns.ConfigWindow.RefreshFooter then
				ns.ConfigWindow:RefreshFooter()
			end
		elseif input == "errors" then
			if #self.errors == 0 then
				self:Print("no captured errors.")
			else
				self:Print(("captured errors (%d):"):format(#self.errors))
				for _, line in ipairs(self.errors) do
					if DEFAULT_CHAT_FRAME then
						DEFAULT_CHAT_FRAME:AddMessage("  " .. line)
					end
				end
			end
		elseif input == "" or input == "config" or input == "options" then
			if ns.ConfigWindow then
				ns.ConfigWindow:Toggle()
			else
				self:ShowConfig()
			end
		else
			self:Print("|cffffffff/parrot|r config   |cffffffff/parrot anchors|r unlock/lock movers   |cffffffff/parrot test|r demo burst   |cffffffff/parrot share|r import/export   |cffffffff/parrot toggle|r enable/disable")
		end
	end

	local LibSink = LibStub("LibSink-2.0", true)
	if LibSink then
		local function sink(addon, text, r, g, b, font, size, outline, sticky, location, icon)
			local storage = LibSink.storageForAddon[addon]
			if storage then
				location = storage.sink20ScrollArea or location or "Notification"
				sticky = storage.sink20Sticky or sticky
			end
			self:ShowMessage(text, location, sticky, r, g, b, font, size, outline, icon)
		end
		local function getScrollAreasChoices()
			local tmp = {}
			for k, v in next, self:GetScrollAreasChoices() do
				tmp[#tmp+1] = v
			end
			return tmp
		end
		self:RegisterSink("Parrot", "Parrot Reforged", nil, sink, getScrollAreasChoices, true)
	end

	local LibQTip = LibStub("LibQTip-1.0", true)
	local activeTip

	local function ReleaseParrotTooltip()
		if not LibQTip then return end
		if activeTip then
			local t = activeTip
			activeTip = nil
			if not LibQTip.IsAcquired or LibQTip:IsAcquired("ParrotReforgedLDBTip") then
				LibQTip:Release(t)
			end
			if t.Hide then
				t:Hide()
			end
		end
	end

	local function ShowInteractiveLDBTooltip(anchorFrame)
		if not LibQTip or not anchorFrame then return false end
		ReleaseParrotTooltip()

		local tip = LibQTip:Acquire("ParrotReforgedLDBTip", 2, "LEFT", "RIGHT")
		activeTip = tip
		if ns.UIStyle and ns.UIStyle.StyleTooltip then
			ns.UIStyle.StyleTooltip(tip)
		end

		local ver = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("Parrot", "Version"))
			or (GetAddOnMetadata and GetAddOnMetadata("Parrot", "Version")) or "1.0.0"
		tip:AddHeader("|TInterface\\Icons\\Spell_Nature_ForceOfNature:16:16:0:0:64:64:5:59:5:59|t  |cffffd100Parrot Reforged|r", "|cff888894v" .. ver .. "|r")
		tip:AddSeparator(1, 0.55, 0.44, 0.16, 0.75)

		local isEnabled = Parrot:IsEnabled()
		local statusStr = isEnabled and ("|cff55ff55" .. L["Enabled"] .. "|r") or ("|cffff5555" .. L["Disabled"] .. "|r")
		local profileStr = "|cffffd100" .. (Parrot.db and Parrot.db:GetCurrentProfile() or "Default") .. "|r"
		local engineStr = Parrot.combatLogBlocked and ("|cffffaa33" .. L["Fallback Mode"] .. "|r") or ("|cff66ddff" .. L["Full CombatLog"] .. "|r")
		local unlocked = Parrot.GetConfigMode and Parrot:GetConfigMode()
		local anchorStr = unlocked and ("|cffffaa33" .. L["Unlocked"] .. "|r") or ("|cff9999a8" .. L["Locked"] .. "|r")

		tip:AddLine("|cffc8c8d0" .. L["Status"] .. "|r", statusStr)
		tip:AddLine("|cffc8c8d0" .. L["Profile"] .. "|r", profileStr)
		tip:AddLine("|cffc8c8d0" .. L["Engine"] .. "|r", engineStr)
		tip:AddLine("|cffc8c8d0" .. L["Scroll areas"] .. "|r", anchorStr)

		tip:AddSeparator(1, 0.35, 0.35, 0.42, 0.65)
		tip:AddLine("|cffffd100" .. L["Quick Actions"] .. "|r", "")

		local l1 = tip:AddLine("  |cffeedd82• " .. L["Open Configuration"] .. "|r", "|cff888894/parrot|r")
		tip:SetLineScript(l1, "OnMouseUp", function()
			ReleaseParrotTooltip()
			Parrot:ShowConfig()
		end)

		local l2 = tip:AddLine("  |cffeedd82• " .. (unlocked and L["Lock Anchors"] or L["Unlock Anchors"]) .. "|r", "|cff888894/parrot anchors|r")
		tip:SetLineScript(l2, "OnMouseUp", function()
			ReleaseParrotTooltip()
			Parrot:SetConfigMode(not (Parrot.GetConfigMode and Parrot:GetConfigMode()))
		end)

		local l3 = tip:AddLine("  |cffeedd82• " .. L["Demo Burst"] .. "|r", "|cff888894/parrot test|r")
		tip:SetLineScript(l3, "OnMouseUp", function()
			Parrot:TestMessages()
		end)

		local l4 = tip:AddLine("  |cffeedd82• " .. L["Import / Export"] .. "|r", "|cff888894/parrot share|r")
		tip:SetLineScript(l4, "OnMouseUp", function()
			ReleaseParrotTooltip()
			Parrot:ShowConfig("sharing")
		end)

		tip:AddSeparator(1, 0.35, 0.35, 0.42, 0.65)
		tip:AddLine("|cffeda55f" .. L["Left-Click"] .. "|r", "|cffb8b8c2" .. L["Open Configuration"] .. "|r")
		tip:AddLine("|cffeda55f" .. L["Right-Click"] .. "|r", "|cffb8b8c2" .. L["Unlock / Lock Anchors"] .. "|r")
		tip:AddLine("|cffeda55f" .. L["Middle-Click"] .. "|r", "|cffb8b8c2" .. L["Demo Burst"] .. "|r")
		tip:AddLine("|cffeda55f" .. L["Shift-Click"] .. "|r", "|cffb8b8c2" .. L["Toggle Parrot"] .. "|r")

		tip:SmartAnchorTo(anchorFrame)
		tip:Show()
		tip:SetAutoHideDelay(0.20, anchorFrame)
		return true
	end

	local LDB = LibStub("LibDataBroker-1.1", true)
	if LDB then
		local ldbSpec = {
			type = "launcher",
			icon = "Interface\\Icons\\Spell_Nature_ForceOfNature",
			label = "Parrot Reforged",
			OnClick = function(_, button)
				ReleaseParrotTooltip()
				if IsShiftKeyDown() then
					if Parrot:IsEnabled() then Parrot:Disable() else Parrot:Enable() end
					Parrot:Print(Parrot:IsEnabled() and L["Enabled"] or L["Disabled"])
					if ns.ConfigWindow and ns.ConfigWindow.RefreshFooter then
						ns.ConfigWindow:RefreshFooter()
					end
					return
				end
				if button == "LeftButton" then
					if ns.ConfigWindow then
						ns.ConfigWindow:Toggle()
					else
						Parrot:ShowConfig()
					end
				elseif button == "RightButton" then
					if Parrot.SetConfigMode then
						Parrot:SetConfigMode(not (Parrot.GetConfigMode and Parrot:GetConfigMode()))
					end
				elseif button == "MiddleButton" then
					Parrot:TestMessages()
				end
			end,
		}
		-- LibDBIcon-1.0 checks OnTooltipShow BEFORE OnEnter; only define OnEnter when LibQTip is available
		-- so LibDBIcon and ElvUI_WindTools MinimapButtons invoke our interactive LibQTip tooltip properly.
		if LibQTip then
			ldbSpec.OnEnter = function(frame)
				ShowInteractiveLDBTooltip(frame)
			end
		else
			ldbSpec.OnTooltipShow = function(tooltip)
				if not tooltip or not tooltip.AddLine then return end
				tooltip:AddLine("|cffffd100Parrot Reforged|r")
				tooltip:AddLine(L["Floating Combat Text of awesomeness. Caw. It'll eat your crackers."], 0.8, 0.8, 0.8, true)
				tooltip:AddLine(" ")
				tooltip:AddLine("|cffeda55f" .. L["Left-Click"] .. ":|r " .. L["Open Configuration"], 0.2, 1, 0.2)
				tooltip:AddLine("|cffeda55f" .. L["Right-Click"] .. ":|r " .. L["Unlock / Lock Anchors"], 0.2, 1, 0.2)
				tooltip:AddLine("|cffeda55f" .. L["Middle-Click"] .. ":|r " .. L["Demo Burst"], 0.2, 1, 0.2)
			end
		end
		local dataObj = LDB:NewDataObject("Parrot", ldbSpec)
		local LDBIcon = LibStub("LibDBIcon-1.0", true)
		if LDBIcon and dataObj then
			LDBIcon:Register("Parrot", dataObj, self.db.profile.minimap)
		end
	end

end

function Parrot_OnAddonCompartmentClick(_, buttonName)
	if buttonName == "RightButton" then
		if Parrot:IsEnabled() then Parrot:Disable() else Parrot:Enable() end
		Parrot:Print(Parrot:IsEnabled() and "enabled" or "disabled")
	else
		Parrot:ShowConfig()
	end
end

function Parrot_OnAddonCompartmentEnter(_, menuButtonFrame)
	if not GameTooltip then return end
	GameTooltip:SetOwner(menuButtonFrame, "ANCHOR_LEFT")
	GameTooltip:AddLine("|cffffd100Parrot Reforged|r")
	GameTooltip:AddLine(L["Floating Combat Text of awesomeness. Caw. It'll eat your crackers."], 0.8, 0.8, 0.8, true)
	GameTooltip:Show()
end

function Parrot_OnAddonCompartmentLeave()
	if GameTooltip then
		GameTooltip:Hide()
	end
end

do
	local fct = {
		"enableFloatingCombatText",
		"floatingCombatTextCombatDamage",
		"floatingCombatTextCombatDamageAllAutos",
		"floatingCombatTextCombatLogPeriodicSpells",
		"floatingCombatTextPetMeleeDamage",
		"floatingCombatTextPetSpellDamage",
		"floatingCombatTextCombatHealing",
		"floatingCombatTextCombatHealingAbsorbTarget",
		"floatingCombatTextCombatHealingAbsorbSelf",
		"floatingCombatTextReactives",
		"floatingCombatTextLowManaHealth",
		"floatingCombatTextDodgeParryMiss",
		"floatingCombatTextCombatState",
		"floatingCombatTextDamageReduction",
	}

	local GLOBAL_FOR_CVAR = {
		enableFloatingCombatText = "SHOW_COMBAT_TEXT",
		floatingCombatTextLowManaHealth = "COMBAT_TEXT_SHOW_LOW_HEALTH_MANA",
		floatingCombatTextCombatState = "COMBAT_TEXT_SHOW_COMBAT_STATE",
		floatingCombatTextDodgeParryMiss = "COMBAT_TEXT_SHOW_DODGE_PARRY_MISS",
		floatingCombatTextDamageReduction = "COMBAT_TEXT_SHOW_RESISTANCES",
		floatingCombatTextReactives = "COMBAT_TEXT_SHOW_REACTIVES",
	}

	local LEGACY_CVAR_ALIASES = {
		floatingCombatTextCombatDamage = { "CombatDamage" },
		floatingCombatTextCombatLogPeriodicSpells = { "CombatLogPeriodicSpells" },
		floatingCombatTextPetMeleeDamage = { "PetMeleeDamage" },
		floatingCombatTextPetSpellDamage = { "PetSpellDamage" },
		floatingCombatTextCombatHealing = { "CombatHealing" },
	}

	local function cvarExists(name)
		if C_CVar and C_CVar.GetCVarDefault then
			local ok, val = pcall(C_CVar.GetCVarDefault, name)
			if ok and val ~= nil then return true end
		end
		if GetCVarDefault then
			local ok, val = pcall(GetCVarDefault, name)
			if ok and val ~= nil then return true end
		end
		return false
	end

	local function SafeSetCVar(var, val)
		if cvarExists(var) then
			if C_CVar and C_CVar.SetCVar then
				pcall(C_CVar.SetCVar, var, val)
			elseif SetCVar then
				pcall(SetCVar, var, val)
			end
		end
	end

	local function setFCT(cvar, on)
		local val = on and "1" or "0"
		SafeSetCVar(cvar, val)
		SafeSetCVar(cvar .. "_v2", val)
		local aliases = LEGACY_CVAR_ALIASES[cvar]
		if aliases then
			for _, alias in ipairs(aliases) do
				SafeSetCVar(alias, val)
				SafeSetCVar(alias .. "_v2", val)
			end
		end
		local gvar = GLOBAL_FOR_CVAR[cvar]
		if gvar then
			_G[gvar] = val
		end
	end

	local function forceApplyEnableFCT(on)
		setFCT("enableFloatingCombatText", on)
		if not on and _G.CombatText then
			pcall(function()
				_G.CombatText:UnregisterAllEvents()
				_G.CombatText:Hide()
			end)
		end
	end

	local function refreshBlizzardCombatText()
		if CombatText_UpdateDisplayedMessages then
			pcall(CombatText_UpdateDisplayedMessages)
		end
		if db and db.gameText and not db.gameSelf and _G.CombatText then
			pcall(function()
				_G.CombatText:UnregisterAllEvents()
				_G.CombatText:Hide()
			end)
		end
	end

	local pendingFCTUpdate = false
	local pendingFCTReset = false

	function Parrot:ResetFCT()
		if InCombatLockdown and InCombatLockdown() then
			pendingFCTReset = true
			pendingFCTUpdate = false
			return
		end
		pendingFCTReset = false
		for _, var in next, fct do
			local default = GetCVarDefault and GetCVarDefault(var)
			if default ~= nil then
				pcall(SetCVar, var, default)
			end
			if cvarExists(var .. "_v2") then
				pcall(SetCVar, var .. "_v2", GetCVarDefault(var .. "_v2"))
			end
		end
		forceApplyEnableFCT(true)
		_G.COMBAT_TEXT_SHOW_LOW_HEALTH_MANA = "1"
		_G.COMBAT_TEXT_SHOW_COMBAT_STATE = "1"
		_G.COMBAT_TEXT_SHOW_DODGE_PARRY_MISS = "1"
		_G.COMBAT_TEXT_SHOW_RESISTANCES = "1"
		_G.COMBAT_TEXT_SHOW_REACTIVES = "1"
		refreshBlizzardCombatText()
	end

	function Parrot:UpdateFCT()
		if InCombatLockdown and InCombatLockdown() then
			pendingFCTUpdate = true
			return
		end
		pendingFCTUpdate = false
		if db and db.gameText then
			forceApplyEnableFCT(db.gameSelf)
			setFCT("floatingCombatTextDodgeParryMiss", db.gameSelf)
			setFCT("floatingCombatTextCombatState", db.gameSelf)
			setFCT("floatingCombatTextDamageReduction", db.gameSelf)
			setFCT("floatingCombatTextReactives", db.gameReactives)
			setFCT("floatingCombatTextLowManaHealth", db.gameLowHealth)

			setFCT("floatingCombatTextCombatDamage", db.gameDamage)
			setFCT("floatingCombatTextCombatDamageAllAutos", db.gameDamage)
			setFCT("floatingCombatTextCombatLogPeriodicSpells", db.gameDamage)

			setFCT("floatingCombatTextPetMeleeDamage", db.gamePetDamage)
			setFCT("floatingCombatTextPetSpellDamage", db.gamePetDamage)

			setFCT("floatingCombatTextCombatHealing", db.gameHealing)
			setFCT("floatingCombatTextCombatHealingAbsorbTarget", db.gameHealing)
			setFCT("floatingCombatTextCombatHealingAbsorbSelf", db.gameHealing)

			refreshBlizzardCombatText()
		end
	end

	Parrot:RegisterEvent("PLAYER_REGEN_ENABLED", function()
		if pendingFCTReset then
			Parrot:ResetFCT()
		elseif pendingFCTUpdate then
			Parrot:UpdateFCT()
		end
	end)

	Parrot:RegisterEvent("PLAYER_ENTERING_WORLD", function()
		Parrot:UpdateFCT()
	end)
end

function Parrot:OnEnable()
	if db and not db.fctDefaultsMigratedV1 then
		db.fctDefaultsMigratedV1 = true
		db.gameText = true
		db.gameSelf = false
		db.gameDamage = false
		db.gamePetDamage = false
		db.gameHealing = false
	end
	self:UpdateFCT()
end

-- Event handling
local nextUID
do
	local uid = 0
	function nextUID()
		uid = uid + 1
		return uid
	end
end

do
	local combatLogHandlers = {}
	local cleuFrame = CreateFrame("Frame")
	local cleuRegistered = false

	cleuFrame:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
			if not cleuRegistered then
				cleuRegistered = true
				cleuFrame:UnregisterEvent("PLAYER_LOGIN")
				cleuFrame:UnregisterEvent("PLAYER_ENTERING_WORLD")
				if not issecure or issecure() then
					pcall(cleuFrame.RegisterEvent, cleuFrame, "COMBAT_LOG_EVENT_UNFILTERED")
				end
				if cleuFrame.IsEventRegistered and not cleuFrame:IsEventRegistered("COMBAT_LOG_EVENT_UNFILTERED") then
					Parrot.combatLogBlocked = true
				end
			end
			return
		end
		if not next(combatLogHandlers) then return end
		local uid = nextUID()
		for mod in next, combatLogHandlers do
			mod:HandleCombatlogEvent(uid, CombatLogGetCurrentEventInfo())
		end
	end)
	cleuFrame:RegisterEvent("PLAYER_LOGIN")
	cleuFrame:RegisterEvent("PLAYER_ENTERING_WORLD")

	function Parrot:RegisterCombatLog(mod)
		if type(mod.HandleCombatlogEvent) ~= "function" then
			error("Bad argument #1 for 'RegisterCombatLog'. Module must contain a function named HandleCombatlogEvent")
		end
		combatLogHandlers[mod] = true
	end

	function Parrot:UnregisterCombatLog(mod)
		combatLogHandlers[mod] = nil
	end
end

do
	local blizzardEventHandlers = {}

	local function OnBlizzardEvent(event, ...)
		local uid = nextUID()
		for mod, func in next, blizzardEventHandlers[event] do
			mod[func](mod, uid, event, ...)
		end
	end

	function Parrot:RegisterBlizzardEvent(mod, event, func)
		if func then
			if type(mod[func]) ~= "function" then
				error(("Bad argument #3 for 'RegisterBlizzardEvent'. Module must contain a function named %s"):format(func))
			end
		elseif type(mod[event]) ~= "function" then
			error(("Bad argument #2 for 'RegisterBlizzardEvent'. Module must contain a function named %s"):format(event))
		end

		if not blizzardEventHandlers[event] then
			local ok = pcall(self.RegisterEvent, self, event, OnBlizzardEvent)
			if not ok then
				return
			end
			blizzardEventHandlers[event] = {}
		end
		if not blizzardEventHandlers[event][mod] then
			blizzardEventHandlers[event][mod] = {}
		end
		blizzardEventHandlers[event][mod] = func or event
	end

	function Parrot:UnregisterBlizzardEvent(mod, event)
		if not blizzardEventHandlers[event] then return end
		blizzardEventHandlers[event][mod] = nil
		if not next(blizzardEventHandlers[event]) then
			pcall(self.UnregisterEvent, self, event)
			blizzardEventHandlers[event] = nil
		end
	end

	function Parrot:UnregisterAllBlizzardEvents(mod)
		for _, modules in next, blizzardEventHandlers do
			modules[mod] = nil
		end
	end
end

-- Config
do
	local LibSharedMedia = LibStub("LibSharedMedia-3.0")

	Parrot.soundValues = LibSharedMedia:List("sound")
	Parrot.fontValues = LibSharedMedia:List("font")
	Parrot.fontWithInheritValues = {}

	local function rebuild(_, mediatype)
		if mediatype == "font" then
			wipe(Parrot.fontWithInheritValues)
			for i, v in next, Parrot.fontValues do
				Parrot.fontWithInheritValues[i] = v
			end
			Parrot.fontWithInheritValues[-1] = L["Inherit"]
		end
	end
	rebuild(nil, "font")

	LibSharedMedia.RegisterCallback(Parrot, "LibSharedMedia_Registered", rebuild)
end

function Parrot:EnsureOptionsLoaded()
	if self.OnOptionsCreate then
		self:SafeCall("Parrot:OnOptionsCreate", self.OnOptionsCreate, self)

		for _, mod in self:IterateModules() do
			if type(mod.OnOptionsCreate) == "function" then
				self:SafeCall("module '" .. (mod.moduleName or "?") .. "':OnOptionsCreate",
					mod.OnOptionsCreate, mod)
			end
		end
		AceConfig:RegisterOptionsTable("Parrot", self.options)
		if AceConfigDialog and AceConfigDialog.SetDefaultSize then
			AceConfigDialog:SetDefaultSize("Parrot", 880, 620)
		end

		self.OnOptionsCreate = nil
	end
end

function Parrot:ShowConfig(sectionKey)
	self:EnsureOptionsLoaded()
	if type(sectionKey) ~= "string" then
		sectionKey = nil
	end
	if ns.ConfigWindow then
		ns.ConfigWindow:Open(sectionKey)
	else
		AceConfigDialog:Open("Parrot")
	end
end

function Parrot:AddOption(name, args)
	self.options.args[name] = args
end

function Parrot:OnOptionsCreate()
	local function setCVarOption(info, value)
		db[info[#info]] = value
		self:UpdateFCT()
	end
	local function disabled()
		return not db.gameText
	end

	self:AddOption("profiles", LibStub("AceDBOptions-3.0"):GetOptionsTable(self.db))
	self.options.args.profiles.order = -1
	local LibDualSpec = LibStub("LibDualSpec-1.0", true)
	if LibDualSpec then
		LibDualSpec:EnhanceOptions(self.options.args.profiles, self.db)
	end

	self:AddOption("general", {
		type = "group",
		name = L["General"],
		desc = L["General settings"],
		disabled = function() return not self:IsEnabled() end,
		order = 1,
		args = {
			interfaceGroup = {
				type = "group",
				inline = true,
				name = L["General settings"],
				order = 1,
				args = {
					minimap = {
						type = "toggle",
						name = L["Minimap icon"] or "Minimap icon",
						desc = L["Show the minimap icon"] or "Show the minimap icon",
						width = 1.7,
						get = function()
							return not (db.minimap and db.minimap.hide)
						end,
						set = function(_, value)
							db.minimap = db.minimap or {}
							db.minimap.hide = not value
							local LDBIcon = LibStub("LibDBIcon-1.0", true)
							if LDBIcon and LDBIcon:IsRegistered("Parrot") then
								LDBIcon:Refresh("Parrot", db.minimap)
							end
						end,
						order = 1,
					},
				},
			},
			lootGroup = {
				type = "group",
				inline = true,
				name = L["Loot"],
				order = 30,
				args = {
					lootCoinIcons = {
						type = "toggle",
						name = L["Use Coin Icons for Money"],
						desc = L["Display inline gold, silver, and copper coin icons instead of letter symbols when looting money."],
						width = 1.85,
						order = 1,
						get = function() return db.lootCoinIcons ~= false end,
						set = function(_, val) db.lootCoinIcons = val end,
					},
					minLootQuality = {
						type = "select",
						name = L["Minimum Loot Quality"],
						desc = L["Ignore looted items below this quality threshold. Epic and higher items automatically trigger an icon glow."],
						width = 1.5,
						order = 2,
						values = {
							[0] = (_G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[0] and _G.ITEM_QUALITY_COLORS[0].hex or "|cff9d9d9d") .. (_G.ITEM_QUALITY0_DESC or "Poor") .. "|r",
							[1] = (_G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[1] and _G.ITEM_QUALITY_COLORS[1].hex or "|cffffffff") .. (_G.ITEM_QUALITY1_DESC or "Common") .. "|r",
							[2] = (_G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[2] and _G.ITEM_QUALITY_COLORS[2].hex or "|cff1eff00") .. (_G.ITEM_QUALITY2_DESC or "Uncommon") .. "|r",
							[3] = (_G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[3] and _G.ITEM_QUALITY_COLORS[3].hex or "|cff0070dd") .. (_G.ITEM_QUALITY3_DESC or "Rare") .. "|r",
							[4] = (_G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[4] and _G.ITEM_QUALITY_COLORS[4].hex or "|cffa335ee") .. (_G.ITEM_QUALITY4_DESC or "Epic") .. "|r",
						},
						get = function() return tonumber(db.minLootQuality) or 0 end,
						set = function(_, val) db.minLootQuality = tonumber(val) or 0 end,
					},
				},
			},
			gameText = {
				type = "group",
				inline = true,
				name = _G.COMBAT_TEXT_LABEL or "Floating Combat Text",
				order = 40,
				get = function(info) return db[info[#info]] end,
				set = setCVarOption,
				args = {
					gameText = {
						type = "toggle",
						name = L["Control game options"],
						desc = L["Whether Parrot should control the default interface's options below.\nThese settings always override manual changes to the default interface options."],
						descStyle = "inline",
						set = function(info, value)
							db[info[#info]] = value
							if value then
								self:UpdateFCT()
							else
								self:ResetFCT()
							end
						end,
						order = 0,
						width = "full",
					},
					gameSelf = {
						type = "toggle",
						name = _G.COMBAT_SELF or "Scrolling Combat Text for Self",
						desc = _G.OPTION_TOOLTIP_SHOW_COMBAT_TEXT or "",
						disabled = disabled,
						width = 1.7,
						order = 1,
					},
					gameDamage = {
						type = "toggle",
						name = _G.SHOW_DAMAGE_TEXT or _G.DAMAGE or "Damage",
						desc = _G.OPTION_TOOLTIP_SHOW_DAMAGE or "",
						disabled = disabled,
						width = 1.7,
						order = 2,
					},
					gamePetDamage = {
						type = "toggle",
						name = _G.SHOW_PET_MELEE_DAMAGE or _G.PET or "Pet Damage",
						desc = _G.OPTION_TOOLTIP_SHOW_PET_MELEE_DAMAGE or "",
						disabled = disabled,
						width = 1.7,
						order = 3,
					},
					gameHealing = {
						type = "toggle",
						name = _G.SHOW_COMBAT_HEALING or _G.HEALS or "Healing",
						desc = _G.OPTION_TOOLTIP_SHOW_COMBAT_HEALING or "",
						disabled = disabled,
						width = 1.7,
						order = 4,
					},
					gameLowHealth = {
						type = "toggle",
						name = _G.COMBAT_TEXT_SHOW_LOW_HEALTH_MANA_TEXT or "Low Mana & Health",
						desc = _G.OPTION_TOOLTIP_COMBAT_TEXT_SHOW_LOW_HEALTH_MANA or "",
						disabled = disabled,
						width = 1.7,
						order = 5,
					},
					gameReactives = {
						type = "toggle",
						name = _G.COMBAT_TEXT_SHOW_REACTIVES_TEXT or "Spell Alerts",
						desc = _G.OPTION_TOOLTIP_COMBAT_TEXT_SHOW_REACTIVES or "",
						disabled = disabled,
						width = 1.7,
						order = 6,
					},
				},
			},
		}
	})

	local addonVersion = "1.0.3"
	if _G.C_AddOns and _G.C_AddOns.GetAddOnMetadata then
		addonVersion = _G.C_AddOns.GetAddOnMetadata("Parrot", "Version") or addonVersion
	elseif _G.GetAddOnMetadata then
		addonVersion = _G.GetAddOnMetadata("Parrot", "Version") or addonVersion
	end

	local function makeAboutLink(order, label, url)
		return {
			type = "input",
			order = order,
			name = label,
			width = "full",
			get = function() return url end,
			set = function() end,
		}
	end

	self:AddOption("about", {
		type = "group",
		name = L["About"],
		desc = L["About Parrot Reforged"],
		order = 999,
		args = {
			infoGroup = {
				type = "group",
				inline = true,
				name = L["About Parrot Reforged"],
				order = 1,
				args = {
					summary = {
						type = "description",
						order = 1,
						fontSize = "medium",
						name = string.format(
							"|cffffd100%s:|r v%s\n|cffffd100%s:|r gOOvER (Original: ckknight, profalbert, nebula)\n|cffffd100%s:|r LGPL-2.1\n\n|cffaaaaaa%s|r",
							L["Version"], addonVersion,
							L["Author"],
							L["License"],
							L["Click any field and press Ctrl+C to copy the link."]
						),
					},
				},
			},
			linksGroup = {
				type = "group",
				inline = true,
				name = L["Links & Resources"],
				order = 10,
				args = {
					github = makeAboutLink(1, L["GitHub Repository"], "https://github.com/gOOvER/Parrot-Reforged"),
					issues = makeAboutLink(2, L["Report Bug / Issues"], "https://github.com/gOOvER/Parrot-Reforged/issues"),
					curseforge = makeAboutLink(3, L["CurseForge"], "https://www.curseforge.com/wow/addons/parrot-reforged"),
					wago = makeAboutLink(4, L["Wago.io"], "https://addons.wago.io/addons/parrot-reforged"),
				},
			},
			donateGroup = {
				type = "group",
				inline = true,
				name = L["Support & Donations"],
				order = 20,
				args = {
					donate = makeAboutLink(1, L["Donation Page"], "https://donate.goover.dev"),
					kofi = makeAboutLink(2, L["Ko-fi"], "https://ko-fi.com/goover"),
					bmc = makeAboutLink(3, L["Buy Me a Coffee"], "https://www.buymeacoffee.com/goover"),
				},
			},
		},
	})
end

_G.Parrot = Parrot
