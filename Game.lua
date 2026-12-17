local _, ns = ...
local L = ns.L

-- The game's guild window, never replaced and never opened by our code (its opening run under our taint could turn
-- the game's own actions against it). A click on our buttons that open it, change a rank or invite a player is taken
-- by a secure button of ours laid over them while the mouse is there: it clicks the game's guild button (the micro
-- menu's), or runs the game's own command (/gpromote, /gdemote, /ginvite), the game answering in its own clean run.
-- In a fight secure buttons cannot be shown: the button then only says so.
--
-- Also here: a small button in the game's window, opening Wanderer's; and the game's guild key opening Wanderer's
-- window (setting takeKey, for this session only, as Wanderer Adventures does with the group finder key).

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean

local function GameWindow() return rawget(_G, "CommunitiesFrame") end
local function GameShown()
	local frame = GameWindow()
	return frame and frame:IsShown() and true or false
end

-- The game's button that opens its guild window; nil while that window is already open.
function ns.GameOpener()
	if GameShown() then return nil end
	return rawget(_G, "GuildMicroButton")
end

local function UseKeyDown()
	local value = Safe(GetCVar, "ActionButtonUseKeyDown")
	return value == true or value == 1 or value == "1"
end

-- Secure buttons over ours --------------------------------------------------------------------------------------------

local overlays = {} -- secure button -> { under, what }

-- What it does now: { "click", button } or { "macro", text }, or nil (our own button then answers alone).
local function Apply(overlay, what)
	local action = what()
	if not action then
		overlay:SetAttribute("type", nil)
		overlay:SetAttribute("clickbutton", nil)
		overlay:SetAttribute("macrotext", nil)
		return false
	end
	overlay:SetAttribute("type", action[1])
	overlay:SetAttribute("clickbutton", action[1] == "click" and action[2] or nil)
	overlay:SetAttribute("macrotext", action[1] == "macro" and action[2] or nil)
	return true
end

-- Laid exactly over our button (in the screen's own measures, never anchored to our window, which would make it
-- unmovable in a fight), out of a fight only.
local function Place(overlay, under, what)
	if InCombatLockdown() or not under:IsVisible() or (under.IsEnabled and not under:IsEnabled()) then return end
	if not Apply(overlay, what) then
		overlay:Hide()
		return
	end
	local left, bottom, width, height = under:GetLeft(), under:GetBottom(), under:GetWidth(), under:GetHeight()
	if not (left and bottom and width and height) then return end
	local scale = under:GetEffectiveScale() / UIParent:GetEffectiveScale()
	overlay:ClearAllPoints()
	overlay:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * scale, bottom * scale)
	overlay:SetSize(width * scale, height * scale)
	overlay:SetFrameStrata(under:GetFrameStrata())
	overlay:SetFrameLevel(math.min(9000, under:GetFrameLevel() + 20))
	overlay:Show()
end

-- Those shown laid again over their button (it moved, or what it does changed: another member chosen), out of a fight.
function ns.PlaceOverlays()
	if InCombatLockdown() then return end
	for overlay, own in pairs(overlays) do
		if overlay:IsShown() then Place(overlay, own.under, own.what) end
	end
end

function ns.PutAwayOverlays()
	if InCombatLockdown() then return end
	for overlay in pairs(overlays) do overlay:Hide() end
end

-- A secure button over `under` doing what(): its click done, after(down) runs (our sound, the roster asked again).
function ns.SecureOver(under, name, what, after)
	if InCombatLockdown() then
		U.AfterFight(name, function() ns.SecureOver(under, name, what, after) end)
		return nil
	end
	local ok, overlay = pcall(CreateFrame, "Button", name, UIParent, "SecureActionButtonTemplate")
	if not ok or not overlay then return nil end
	overlay:RegisterForClicks("AnyUp", "AnyDown")
	overlay:Hide()
	overlay.padIgnored = true
	overlays[overlay] = { under = under, what = what }
	overlay:SetScript("OnEnter", function()
		local run = under:GetScript("OnEnter")
		if run then run(under) end
	end)
	overlay:SetScript("OnLeave", function(self)
		local run = under:GetScript("OnLeave")
		if run then run(under) end
		if not InCombatLockdown() then self:Hide() end
	end)
	-- (registered for both halves of a press: ours for the one the game acts on)
	overlay:SetScript("PostClick", function(_, _, down)
		if down ~= nil and (down and true or false) ~= UseKeyDown() then return end
		Skin.Play("click")
		if after then after() end
	end)
	under:HookScript("OnEnter", function() Place(overlay, under, what) end)
	return overlay
end

-- Our button's own click, when no secure button took it (a fight, a controller): what to do instead.
function ns.SecureSaid()
	if InCombatLockdown() then return W.Print(L.AFTER_FIGHT) end
	W.Print(L.USE_MOUSE)
end

-- The game's window --------------------------------------------------------------------------------------------------

-- Our button that opens the game's guild window (a controller presses the game's own key for it).
function ns.GameButton(under, name)
	under.padBinding = function() return not GameShown() and "TOGGLEGUILDTAB" or nil end
	return ns.SecureOver(under, name, function()
		local target = ns.GameOpener()
		return target and { "click", target } or nil
	end)
end

function ns.OpenGameSaid()
	if InCombatLockdown() then return W.Print(L.AFTER_FIGHT) end
	if GameShown() then return W.Print(L.GAME_ALREADY_OPEN) end
	W.Print(L.GAME_OPEN_YOURSELF)
end

-- A rank changed by the game's own command: one step, for that member.
function ns.RankButton(under, up)
	return ns.SecureOver(under, up and "WandererGuildPromote" or "WandererGuildDemote", function()
		local member = ns.CardMember and ns.CardMember()
		local can = ns.Guild().can
		if not (member and ((up and can.promote) or (not up and can.demote))) then return nil end
		return { "macro", (up and "/gpromote " or "/gdemote ") .. member.full }
	end, function() ns.AskAgainSoon() C_Timer.After(1, ns.Ask) end)
end

-- A player invited into the guild by the game's own command, the name taken from a field.
function ns.InviteButton(under, field)
	return ns.SecureOver(under, "WandererGuildInvite", function()
		local name = field and strtrim(field:GetText() or "") or ""
		if name == "" or name:find("[%s/]") or not ns.Guild().can.invite then return nil end
		return { "macro", "/ginvite " .. name }
	end, function()
		field:SetText("")
		field:ClearFocus()
		ns.AskAgainSoon()
		C_Timer.After(2, ns.Ask)
	end)
end

-- The button in the game's window ------------------------------------------------------------------------------------

local inGame

function ns.RefreshGameButton()
	if not inGame then return end
	local settings = ns.Settings()
	inGame:SetShown(settings ~= nil and settings.enabled and settings.gameButton and true or false)
end

function ns.InstallGameButton()
	local frame = GameWindow()
	if inGame or not frame then return inGame ~= nil end
	inGame = Skin.SmallButton(frame, Skin.GlyphText("chevron", "label") .. " " .. L.ADDON, function() ns.Open() end, L.GAME_BUTTON_TIP, 20)
	inGame:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -4, 4)
	inGame:SetFrameLevel(frame:GetFrameLevel() + 20)
	ns.RefreshGameButton()
	return true
end

function ns.WatchGameWindow()
	if ns.InstallGameButton() then return end
	local events = CreateFrame("Frame")
	events:RegisterEvent("ADDON_LOADED")
	events:SetScript("OnEvent", function(self)
		if ns.InstallGameButton() then self:UnregisterEvent("ADDON_LOADED") end
	end)
end

-- The game's guild key -------------------------------------------------------------------------------------------------
-- An override binding on our own frame, out of a fight only, set again when the keys change; the player's key
-- bindings stay as they are. The game's button in the menu bar still opens the game's window.

local GAME_KEYS = { "TOGGLEGUILDTAB" }
local keyOwner, takenKeys

function ns.PlaceKey()
	if InCombatLockdown() then return U.AfterFight("guildKey", ns.PlaceKey) end
	local settings = ns.Settings()
	local keys = {}
	if ns.ready and settings and settings.enabled and settings.takeKey ~= false and GetBindingKey then
		for _, action in ipairs(GAME_KEYS) do
			for _, key in ipairs({ Safe(GetBindingKey, action) }) do
				key = Clean(key)
				if type(key) == "string" and key ~= "" then keys[#keys + 1] = key end
			end
		end
	end
	table.sort(keys)
	local now = table.concat(keys, ",")
	if now == (takenKeys or "") then return end
	takenKeys = now
	keyOwner = keyOwner or CreateFrame("Frame")
	Safe(ClearOverrideBindings, keyOwner)
	for _, key in ipairs(keys) do Safe(SetOverrideBinding, keyOwner, false, key, "WANDERERGUILD_TOGGLE") end
end
ns.TakenKeys = function() return takenKeys end -- (tests)

function ns.WatchKeys()
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "UPDATE_BINDINGS", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED" }) do events:RegisterEvent(event) end
	events:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_REGEN_DISABLED" then return ns.PutAwayOverlays() end
		ns.PlaceKey()
	end)
	ns.PlaceKey()
end
