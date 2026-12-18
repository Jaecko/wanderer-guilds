local _, ns = ...
local L = ns.L

-- The game's guild window, never replaced and never opened by our code (its opening run under our taint could turn
-- the game's own actions against it). Our buttons that open it, change a rank or invite a player each have a secure
-- button of the game's kind laid exactly over them: it clicks the game's guild button (the micro menu's), or runs the
-- game's own command (/gpromote, /gdemote, /ginvite), the game answering in its own clean run: Wanderer's kit
-- (Skin.SecureOver), hidden in a fight, reached and pressed by the controller. In a fight, our own button under them
-- only says to wait.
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

-- Secure buttons over ours (the kit's: Skin.SecureOver, on the window's carrier) -------------------------------------

local function Window() return ns.Window and ns.Window() end
function ns.SecureOver(under, name, what, after) return Skin.SecureOver(Window(), under, name, what, after) end
function ns.Carrier() return Skin.SecureCarrier(Window()) end -- (tests)

-- Our button's own click, when no secure button took it (a fight, a controller): what to do instead.
function ns.SecureSaid()
	if InCombatLockdown() then return W.Print(L.AFTER_FIGHT) end
	W.Print(L.USE_MOUSE)
end

-- The game's window --------------------------------------------------------------------------------------------------

-- Our button that opens the game's guild window (a controller presses the game's own key for it).
function ns.GameButton(under, name)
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
