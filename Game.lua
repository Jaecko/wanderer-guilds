local _, ns = ...
local L = ns.L

-- The game's guild window, never replaced and never opened by our code (its opening run under our taint could turn
-- the game's own actions against it). Our buttons that open it, change a rank or invite a player each have a secure
-- button of the game's kind laid exactly over them: it clicks the game's guild button (the micro menu's), or runs the
-- game's own command (/gpromote, /gdemote, /ginvite), the game answering in its own clean run. They hang on a carrier
-- of their own (as Wanderer Professions' spell buttons): never children of our window (a protected child would lock
-- it in a fight), hidden by the game's state driver as a fight begins and shown again after only while our window is.
-- A controller reaches them through the window's outside pieces and presses them by name. In a fight, our own button
-- under them only says to wait.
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

local CARRIER_DRIVER = "[combat] on; off"
local CARRIER_SNIPPET = [[
	if newstate == "on" then self:Hide() elseif self:GetAttribute("wanted") then self:Show() end
]]
local carrier
local secure = {} -- secure button -> { under, what }

-- What it does now: { "click", button } or { "macro", text }, or nil (our own button then answers alone).
local function Apply(button, what)
	local action = what()
	button:SetAttribute("type", action and action[1] or nil)
	button:SetAttribute("clickbutton", action and action[1] == "click" and action[2] or nil)
	button:SetAttribute("macrotext", action and action[1] == "macro" and action[2] or nil)
	return action ~= nil
end

-- Laid exactly over our button, in the screen's own measures, with what it does now; hidden when our button is not
-- shown or has nothing to do. Out of a fight only.
local function Place(button, under, what)
	if InCombatLockdown() then return end
	if not (under:IsVisible() and not (under.IsEnabled and under:IsEnabled() == false) and Apply(button, what)) then
		button:Hide()
		return
	end
	local left, bottom, width, height = under:GetLeft(), under:GetBottom(), under:GetWidth(), under:GetHeight()
	if not (left and bottom and width and height) then return button:Hide() end
	local scale = under:GetEffectiveScale() / UIParent:GetEffectiveScale()
	button:ClearAllPoints()
	button:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * scale, bottom * scale)
	button:SetSize(width * scale, height * scale)
	button:SetFrameStrata(under:GetFrameStrata())
	button:SetFrameLevel(math.min(9000, under:GetFrameLevel() + 20))
	button:Show()
end

function ns.PlaceOverlays()
	if InCombatLockdown() or not (carrier and carrier:IsShown()) then return end
	for button, own in pairs(secure) do Place(button, own.under, own.what) end
end

local function Carrier()
	if carrier then return carrier end
	carrier = CreateFrame("Frame", "WandererGuildSecure", UIParent, "SecureHandlerStateTemplate")
	carrier:Hide()
	carrier:SetAttribute("wanted", false)
	carrier:SetAttribute("_onstate-combat", CARRIER_SNIPPET)
	if rawget(_G, "RegisterStateDriver") then _G.RegisterStateDriver(carrier, "combat", CARRIER_DRIVER) end
	-- (a window dragged, resized, a card drawn again: the buttons follow)
	local since = 0
	carrier:SetScript("OnUpdate", function(_, elapsed)
		since = since + elapsed
		if since < 0.2 then return end
		since = 0
		ns.PlaceOverlays()
	end)
	return carrier
end
function ns.Carrier() return carrier end
function ns.SecureButtons() return secure end -- (tests) -- (the window's pieces outside it, for the controller)

-- The carrier shown while our window is (out of a fight; after it, as the window is then).
function ns.SyncOverlays()
	if not carrier then return end
	if InCombatLockdown() then return U.AfterFight("guildCarrier", ns.SyncOverlays) end
	local want = ns.WindowShown and ns.WindowShown() or false
	carrier:SetAttribute("wanted", want)
	carrier:SetShown(want)
	if want then ns.PlaceOverlays() end
end
ns.PutAwayOverlays = ns.SyncOverlays

-- A secure button over `under` doing what(); its click done, after() runs (the roster asked again...).
function ns.SecureOver(under, name, what, after)
	if InCombatLockdown() then
		U.AfterFight(name, function() ns.SecureOver(under, name, what, after) end)
		return nil
	end
	local ok, button = pcall(CreateFrame, "Button", name, Carrier(), "SecureActionButtonTemplate")
	if not ok or not button then return nil end
	button:RegisterForClicks("AnyUp", "AnyDown")
	button:Hide()
	secure[button] = { under = under, what = what }
	-- (its words and hover are our button's)
	button:SetScript("OnEnter", function()
		local run = under:GetScript("OnEnter")
		if run then run(under) end
	end)
	button:SetScript("OnLeave", function()
		local run = under:GetScript("OnLeave")
		if run then run(under) end
	end)
	button.padTip = under.padTip
	-- (registered for both halves of a press: ours for the one the game acts on)
	button:SetScript("PostClick", function(_, _, down)
		if down ~= nil and (down and true or false) ~= UseKeyDown() then return end
		Skin.Play("click")
		if after then after() end
	end)
	return button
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
		if name == "" or name:find("[%s/]") or not ns.Guild().can.invite or ns.Banned(name) then return nil end
		return { "macro", "/ginvite " .. name }
	end, function()
		field:SetText("")
		field:ClearFocus()
		ns.AskAgainSoon()
		C_Timer.After(2, ns.Ask)
	end)
end

-- What our invite button says when its own click is the one heard (no name, one of your blacklist, a fight, the pad).
function ns.InviteSaid(field)
	local name = field and strtrim(field:GetText() or "") or ""
	if InCombatLockdown() then return W.Print(L.AFTER_FIGHT) end
	if name == "" then return W.Print(L.INVITE_NAME_FIRST) end
	local banned = ns.Banned(name)
	if banned then return W.Print(L.INVITE_BANNED:format(banned.name)) end
	W.Print(L.USE_MOUSE)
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
	for _, event in ipairs({ "UPDATE_BINDINGS", "PLAYER_ENTERING_WORLD" }) do events:RegisterEvent(event) end
	events:SetScript("OnEvent", function() ns.PlaceKey() end)
	ns.PlaceKey()
end
