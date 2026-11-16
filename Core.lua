-- Grid2 Mana Colors
-- Adds a Grid2 status, "mana-colors", that colours a bar by the unit's mana percentage, and maps it onto
-- Grid2's "power-bar-color" indicator above the stock "power" status. Units whose current power isn't mana
-- (warriors, rogues, druids in bear/cat form) fall through to "power" and keep their normal colour.
--
-- Colours come from up to MAX_STOPS colour stops. Each stop has an on/off switch, a mana percentage and a
-- colour. Active stops are sorted by percentage, so the order they're listed in doesn't matter.
--   Blended:    each stop's colour is exact at its percentage and blends into its neighbours; solid below the
--               lowest stop and above the highest.
--   Hard bands: a stop's colour applies at or below its percentage, down to the next lower stop. Above the
--               highest stop the highest colour continues, so its percentage has no effect.
--
-- Why this works with secret combat values (references: Blizzard UI source, github.com/Gethe/wow-ui-source,
-- branch "forever"):
--   UnitPowerPercent(unit, powerType, unmodified, curve) evaluates an optional curve against the percentage
--   inside the client and returns the curve's value (Blizzard_APIDocumentationGenerated/UnitDocumentation.lua,
--   UnitPowerPercent). With a colour curve (C_CurveUtil.CreateColorCurve, CurveUtilDocumentation.lua) the result
--   is a ColorMixin (LuaColorCurveObjectAPIDocumentation.lua, Evaluate). The add-on never compares or does maths
--   on it: Grid2's bar colour indicator passes r, g, b straight to SetVertexColor (Grid2/modules/IndicatorBar.lua,
--   BarColor_OnUpdate), which accepts secret values. Grid2's own health colours use the same method with
--   UnitHealthPercent (Grid2/modules/StatusHealth.lua, Health:GetColor).
--
-- Grid2 integration:
--   Grid2.setupFunc[type] + Grid2:RegisterStatus, as Grid2's own statuses register (Grid2/modules/StatusMana.lua).
--   Grid2:DbSetStatusDefaultValue adds the status to every profile (Grid2/GridDefaults.lua).
--   Grid2 builds statuses and indicator maps at login in LoadConfig -> UpdateDefaults, SetupTheme, Setup
--   (Grid2/GridCore.lua, GridSetup.lua); a post-hook on UpdateDefaults adds our map entry before Setup reads it.
--   Grid2.RegisterRosterUnitEvent (Grid2/GridRosterUnitEvents.lua) for power events, as Grid2's mana status does.
--
-- Settings page: Blizzard's vertical-list settings (Blizzard_Settings_Shared/Blizzard_ImplementationReadme.lua),
-- with native sliders, checkboxes and colour swatches (Blizzard_Settings.lua, Settings.CreateColorSwatch).

local ADDON = ...

local STATUS_NAME = "mana-colors"
local STATUS_TYPE = "manacolors"
local INDICATOR = "power-bar-color"
local PRIORITY = 60 -- above Grid2's "power" status on the same indicator (51 in Grid2's default layout)
local POWER_MANA = 0 -- Enum.PowerType.Mana
local MAX_STOPS = 6
local SCHEMA = 4

-- Colours are AARRGGBB hex strings: the value type Blizzard's settings colour swatch reads and writes
-- (Blizzard_SettingControls.lua, SettingsColorSwatchMixin: GenerateHexColor / CreateColorFromHexString).
local DEFAULT_STOPS = {
	{ enabled = true, pct = 90, color = "ff0080ff" }, -- blue (Grid2's own mana colour, 0/0.5/1)
	{ enabled = true, pct = 60, color = "ff33cc4d" }, -- green: blends via teal to blue and via yellow to orange
	{ enabled = true, pct = 30, color = "ffff8c00" }, -- orange
	{ enabled = true, pct = 15, color = "ffff1a1a" }, -- red
	{ enabled = false, pct = 75, color = "ff00b3b3" }, -- teal (spare)
	{ enabled = false, pct = 5, color = "ffb31ab3" }, -- purple (spare)
}
local DEFAULTS = { enabled = true, blend = true }

local db
local PREFIX = "|cff3399ffGrid2 Mana Colors:|r"
local function Print(...) print(PREFIX, ...) end

-------------------------------------------------------------------------------
-- Colour curve
-------------------------------------------------------------------------------

local curve = C_CurveUtil.CreateColorCurve()
local activeCount = 0

-- Active stops, lowest percentage first. Stops at a percentage already taken are skipped, so the curve's
-- points always increase.
local function ActiveStops()
	local list = {}
	for i, s in ipairs(db.stops) do
		if s.enabled then
			list[#list + 1] = { index = i, pct = math.min(math.max(math.floor(s.pct), 0), 100), color = s.color }
		end
	end
	table.sort(list, function(a, b)
		if a.pct ~= b.pct then return a.pct < b.pct end
		return a.index < b.index
	end)
	local out = {}
	for _, s in ipairs(list) do
		if #out == 0 or out[#out].pct < s.pct then out[#out + 1] = s end
	end
	return out
end

local function BuildCurve()
	local stops = ActiveStops()
	activeCount = #stops
	curve:ClearPoints()
	if activeCount == 0 then return end
	local function C(s) return CreateColorFromHexString(s.color) end
	if db.blend then
		curve:SetType(Enum.LuaCurveType.Linear)
		if stops[1].pct > 0 then curve:AddPoint(0, C(stops[1])) end
		for _, s in ipairs(stops) do curve:AddPoint(s.pct / 100, C(s)) end
		if stops[activeCount].pct < 100 then curve:AddPoint(1, C(stops[activeCount])) end
	else
		-- Step curve: assumed to hold each point's value until the next point (the API docs only say it
		-- "snaps to values exactly", LuaCurveObjectConstantsDocumentation.lua).
		curve:SetType(Enum.LuaCurveType.Step)
		curve:AddPoint(0, C(stops[1]))
		for i = 1, activeCount - 1 do
			curve:AddPoint(stops[i].pct / 100, C(stops[i + 1]))
		end
	end
end

-------------------------------------------------------------------------------
-- Grid2 status
-------------------------------------------------------------------------------

local Status = Grid2.statusPrototype:new(STATUS_NAME)

local function OnPowerEvent(self, _, unit, powerType)
	if powerType == "MANA" or powerType == nil then -- nil: UNIT_DISPLAYPOWER (form change)
		self:UpdateIndicators(unit)
	end
end

function Status:OnEnable()
	self:RegisterRosterUnitEvent("UNIT_POWER_UPDATE", OnPowerEvent)
	self:RegisterRosterUnitEvent("UNIT_MAXPOWER", OnPowerEvent)
	self:RegisterRosterUnitEvent("UNIT_DISPLAYPOWER", OnPowerEvent)
end

function Status:OnDisable()
	Grid2.UnregisterRosterUnitEvent(self, "UNIT_POWER_UPDATE")
	Grid2.UnregisterRosterUnitEvent(self, "UNIT_MAXPOWER")
	Grid2.UnregisterRosterUnitEvent(self, "UNIT_DISPLAYPOWER")
end

-- Only when mana is the unit's current power, like Grid2's mana status by default. With every stop off,
-- the bar falls back to Grid2's own colour.
function Status:IsActive(unit)
	return db.enabled and activeCount > 0 and UnitPowerType(unit) == POWER_MANA
end

function Status:GetColor(unit)
	local r, g, b = UnitPowerPercent(unit, POWER_MANA, false, curve):GetRGB()
	return r, g, b, 1
end

function Status:UpdateDB() end

Grid2.setupFunc[STATUS_TYPE] = function(baseKey, dbx)
	Grid2:RegisterStatus(Status, { "color" }, baseKey, dbx)
	return Status
end

Grid2:DbSetStatusDefaultValue(STATUS_NAME, { type = STATUS_TYPE })

local function Refresh()
	BuildCurve()
	if Status.enabled then Status:UpdateAllUnits() end
end

-- Map the status onto the mana bar colour once per Grid2 profile. After that the mapping is the user's:
-- removing it in /grid2 sticks, and /g2mc remap puts it back.
local function MapIntoProfile(force)
	if not (Grid2.db and db) then return end
	local profile = Grid2.db:GetCurrentProfile()
	if db.mappedProfiles[profile] and not force then return end
	local p = Grid2.db.profile
	if p.indicators and p.indicators[INDICATOR] then
		Grid2:DbSetMap(INDICATOR, STATUS_NAME, PRIORITY)
		db.mappedProfiles[profile] = true
		return true
	end
end

hooksecurefunc(Grid2, "UpdateDefaults", function() MapIntoProfile(false) end)

-- In /grid2 the status shows under Mana with a pointer to this add-on's page, instead of Grid2's default
-- colour pickers, which wouldn't apply (Grid2Options/GridStatuses.lua, RegisterStatusOptions).
EventUtil.ContinueOnAddOnLoaded("Grid2Options", function()
	Grid2Options:RegisterStatusOptions(STATUS_TYPE, "mana", function(_, _, options)
		options.g2mcInfo = {
			type = "description",
			order = 10,
			fontSize = "medium",
			name = "Colours the mana bar by how much mana is left. Set the colours in "
				.. "Options > AddOns > Grid2 Mana Colors, or type /g2mc.",
		}
	end, { titleIcon = "Interface\\Icons\\Inv_potion_72" })
end)

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------

local category, ResetAll
local function Var(key) return "GRID2MANACOLORS_" .. key:upper() end
local function StopVar(i, key) return Var(("stop%d_%s"):format(i, key)) end

local function BuildSettings()
	local layout
	category, layout = Settings.RegisterVerticalLayoutCategory("Grid2 Mana Colors")

	local function Register(variable, key, tbl, varType, name, default)
		local s = Settings.RegisterAddOnSetting(category, variable, key, tbl, varType, name, default)
		s:SetValueChangedCallback(Refresh)
		return s
	end

	Settings.CreateCheckbox(category,
		Register(Var("enabled"), "enabled", db, Settings.VarType.Boolean, "Colour mana bars", DEFAULTS.enabled),
		"Off: Grid2's normal mana colour.")
	Settings.CreateCheckbox(category,
		Register(Var("blend"), "blend", db, Settings.VarType.Boolean, "Blend between colours", DEFAULTS.blend),
		"On: the colour shifts smoothly from one stop to the next.\n\n"
			.. "Off: hard bands. Each colour applies at or below its percentage, down to the next lower stop; "
			.. "the highest stop's colour fills everything above.")

	for i = 1, MAX_STOPS do
		local stop, def = db.stops[i], DEFAULT_STOPS[i]
		layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(("Colour stop %d"):format(i), ""))

		local onInit = Settings.CreateCheckbox(category,
			Register(StopVar(i, "enabled"), "enabled", stop, Settings.VarType.Boolean, "Use this stop", def.enabled),
			"Turn this colour stop on or off. Stops can be in any order; they're sorted by percentage.")
		local function IsOn() return stop.enabled end

		local o = Settings.CreateSliderOptions(0, 100, 1)
		o:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v) return ("%d%%"):format(v) end)
		local pctInit = Settings.CreateSlider(category,
			Register(StopVar(i, "pct"), "pct", stop, Settings.VarType.Number, "Mana at", def.pct), o,
			"The mana percentage where this colour applies. If two active stops share a percentage, the "
				.. "lower-numbered one is used.")
		pctInit:SetParentInitializer(onInit, IsOn)

		local colInit = Settings.CreateColorSwatch(category,
			Register(StopVar(i, "color"), "color", stop, Settings.VarType.String, "Colour", def.color),
			"Click to change.")
		colInit:SetParentInitializer(onInit, IsOn)
	end

	layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Reset", ""))
	layout:AddInitializer(CreateSettingsButtonInitializer("Defaults", "Reset all", function()
		ResetAll()
	end, "Back to blue at 90%, green at 60%, orange at 30%, red at 15%, blended; stops 5 and 6 off.", true))

	Settings.RegisterAddOnCategory(category)
end

-- Through Settings.SetValue so an open settings page updates too; falls back to writing the table directly.
local function SetValue(variable, tbl, key, value)
	if not pcall(Settings.SetValue, variable, value) then tbl[key] = value end
	Refresh()
end

ResetAll = function()
	for k, v in pairs(DEFAULTS) do SetValue(Var(k), db, k, v) end
	for i, def in ipairs(DEFAULT_STOPS) do
		for k, v in pairs(def) do SetValue(StopVar(i, k), db.stops[i], k, v) end
	end
	Refresh()
	Print("reset to defaults.")
end

-------------------------------------------------------------------------------
-- Slash command
-------------------------------------------------------------------------------

local function PrintStatus()
	local parts = {}
	for _, s in ipairs(ActiveStops()) do
		parts[#parts + 1] = ("|c%s%d%%|r"):format(s.color, s.pct)
	end
	Print(("%s, %s. Active stops: %s."):format(
		db.enabled and "|cff00ff00on|r" or "|cffff4040off|r",
		db.blend and "blended" or "hard bands",
		#parts > 0 and table.concat(parts, ", ") or "none (Grid2's own colour is used)"))
	print("  /g2mc opens the settings. /g2mc on | off | toggle | blend | bands | stop <1-"
		.. MAX_STOPS .. "> on|off|<0-100> | reset | remap | status")
end

SLASH_GRID2MANACOLORS1 = "/g2mc"
SLASH_GRID2MANACOLORS2 = "/grid2manacolors"
SlashCmdList.GRID2MANACOLORS = function(msg)
	local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
	if not category then
		Print("still loading.")
	elseif cmd == "" or cmd == "options" or cmd == "config" then
		Settings.OpenToCategory(category:GetID())
	elseif cmd == "help" or cmd == "status" then
		PrintStatus()
	elseif cmd == "on" or cmd == "off" or cmd == "toggle" then
		SetValue(Var("enabled"), db, "enabled", (cmd == "on") or (cmd == "toggle" and not db.enabled))
		PrintStatus()
	elseif cmd == "blend" or cmd == "bands" then
		SetValue(Var("blend"), db, "blend", cmd == "blend")
		PrintStatus()
	elseif cmd == "stop" then
		local i, what = arg:match("^(%d+)%s*(%S*)$")
		i = tonumber(i)
		local n = tonumber(what)
		if not (i and db.stops[i]) then
			Print(("/g2mc stop <1-%d> on | off | <0-100>"):format(MAX_STOPS))
		elseif what == "on" or what == "off" then
			SetValue(StopVar(i, "enabled"), db.stops[i], "enabled", what == "on")
			PrintStatus()
		elseif n and n >= 0 and n <= 100 then
			SetValue(StopVar(i, "pct"), db.stops[i], "pct", math.floor(n))
			PrintStatus()
		else
			Print(("/g2mc stop %d on | off | <0-100>"):format(i))
		end
	elseif cmd == "reset" then
		ResetAll()
	elseif cmd == "remap" then
		if MapIntoProfile(true) then
			Print("mapped onto the mana bar colour in this Grid2 profile. /reload to apply.")
		else
			Print("this Grid2 profile has no '" .. INDICATOR .. "' indicator.")
		end
	else
		PrintStatus()
	end
end

-------------------------------------------------------------------------------
-- Load
-------------------------------------------------------------------------------

-- Saved settings from versions before 0.4.0 used fixed full/mid/low/crit keys.
local function Migrate()
	if (db.schema or 0) >= SCHEMA then return end
	local old = { "full", "mid", "low", "crit" }
	for i, prefix in ipairs(old) do
		local stop = db.stops[i]
		local r, g, b = db[prefix .. "R"], db[prefix .. "G"], db[prefix .. "B"] -- 0.1.0
		if r and g and b then stop.color = CreateColor(r, g, b, 1):GenerateHexColor() end
		if db[prefix .. "Color"] then stop.color = db[prefix .. "Color"] end -- 0.2.0-0.3.0
		local pct = db[prefix .. "Pct"]
		if pct then
			if prefix == "full" and pct == 50 and not db.midPct then pct = 90 end -- 0.1.0-0.2.0 default
			stop.pct = pct
		end
		db[prefix .. "R"], db[prefix .. "G"], db[prefix .. "B"] = nil, nil, nil
		db[prefix .. "Color"], db[prefix .. "Pct"] = nil, nil
	end
	db.schema = SCHEMA
end

EventUtil.ContinueOnAddOnLoaded(ADDON, function()
	Grid2ManaColorsDB = Grid2ManaColorsDB or {}
	db = Grid2ManaColorsDB
	for k, v in pairs(DEFAULTS) do
		if db[k] == nil then db[k] = v end
	end
	db.mappedProfiles = db.mappedProfiles or {}
	db.stops = db.stops or {}
	for i, def in ipairs(DEFAULT_STOPS) do
		db.stops[i] = db.stops[i] or {}
		for k, v in pairs(def) do
			if db.stops[i][k] == nil then db.stops[i][k] = v end
		end
	end
	Migrate()
	BuildCurve()
	BuildSettings()
end)
