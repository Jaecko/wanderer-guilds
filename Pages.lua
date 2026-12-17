local _, ns = ...
local L = ns.L

-- The other pages of the window.
-- Journal: "since your last visit" in a line at the top, then every entry kept by Wanderer, newest first, a kind
--   to narrow it; a click on an entry about a member opens that member.
-- The guild: its message of the day and its information whole (a web address in them: copied in one click), its
--   members counted (characters, players, online), its ranks with how many in each, its next events of the calendar.
-- Officers (only with a rank that does something): the players gone for a while, all their characters counted
--   together, how long ago the most recent was seen; and the field to invite a player into the guild.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean

local logPage, logList, kindBox
local guildPage, officersPage, idleList, idleBox
local kindChosen = ""

-- Web addresses -------------------------------------------------------------------------------------------------------

-- The first web address of a text (discord.gg/..., https://..., www....), or nil.
function ns.Address(text)
	if type(text) ~= "string" then return nil end
	local found = text:match("https?://[%w%-%._~:/%?#%[%]@!%$&'%(%)%*%+,;=%%]+")
		or text:match("www%.[%w%-%.]+[%w%-%._~:/%?#%%=&]*")
		or text:match("discord%.gg/[%w%-]+") or text:match("discord%.com/invite/[%w%-]+")
	if found then found = found:gsub("[%.,;:%)]+$", "") end
	return found
end

function ns.CopyAddress(text)
	local address = ns.Address(text)
	if address then Skin.ShowCopy(L.COPY_LINK, address) return true end
	return false
end

-- Journal ----------------------------------------------------------------------------------------------------------------

local function When(t)
	local ago = math.max(0, (time and time() or 0) - (t or 0))
	if ago < 3600 * 20 and date and date("%d", t) == date("%d") then return L.TODAY end
	if ago < 86400 * 2 and date and date("%d", t) == date("%d", (time() or 0) - 86400) then return L.YESTERDAY end
	return U.AgoWords(ago)
end

local logEntries = {}
local function DrawLog()
	if not logList then return end
	wipe(logEntries)
	local log = ns.Log()
	for at = #log, 1, -1 do
		local entry = log[at]
		if kindChosen == "" or entry.kind == kindChosen then logEntries[#logEntries + 1] = entry end
	end
	local offset = logList:Clamp(#logEntries)
	for index, row in ipairs(logList.rows) do
		local entry = logEntries[offset + index]
		if entry then
			local kind = ns.KINDS[entry.kind] or ns.KINDS.motd
			row:Fill({ name = ns.Sentence(entry), color = Skin.COLORS.text, entry = entry,
				tip = entry.kind == "motd" and entry.text or nil },
				false, { when = Skin.Colorize(When(entry.t), "muted") }, L[kind.word], kind.tone)
		else
			row:Fill(nil)
		end
	end
	logList.empty:SetText(ns.Settings() and ns.Settings().log == false and L.LOG_OFF or L.LOG_EMPTY)
	logList.empty:SetShown(logEntries[1] == nil)
	-- Since your last visit.
	local since, at = ns.Since()
	local words
	if not at then
		words = L.SINCE_FIRST
	elseif not since[1] then
		words = L.SINCE_NOTHING:format(When(at))
	else
		local parts = {}
		for index = #since, math.max(1, #since - 5), -1 do parts[#parts + 1] = ns.Sentence(since[index]) end
		words = L.SINCE_SOME:format(When(at)) .. " " .. table.concat(parts, "  ·  ")
		if #since > 6 then words = words .. "  " .. Skin.Colorize(L.AND_MORE:format(#since - 6), "muted") end
	end
	logPage.since.text:SetText(words)
	logPage.since:SetHeight(logPage.since.text:GetStringHeight() + 16)
end

local function BuildLog(page)
	logPage = page
	page.since = Skin.Panel(page)
	page.since:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	page.since:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	page.since.text = Skin.Text(page.since, "GameTooltipText", "text")
	page.since.text:SetJustifyH("LEFT")
	page.since.text:SetPoint("TOPLEFT", page.since, "TOPLEFT", 10, -8)
	page.since.text:SetPoint("RIGHT", page.since, "RIGHT", -10, 0)
	kindBox = Skin.Dropdown(page, function()
		local choices = { { id = "", label = L.KIND_ALL } }
		for _, kind in ipairs({ "join", "leave", "rank", "level", "motd" }) do choices[#choices + 1] = { id = kind, label = L[ns.KINDS[kind].word] } end
		return choices
	end, function() return kindChosen end, function(id)
		kindChosen = id
		logList.offset = 0
		DrawLog()
	end, L.KIND_ALL, 140, 200)
	logList = Skin.Table(page, {
		width = 600, rows = 12, most = 40, icon = false, nameTitle = L.COL_EVENT,
		columns = { { key = "when", title = L.COL_WHEN, width = 120 } },
		onClick = function(entry)
			local item = entry.entry
			if item.kind == "motd" then return ns.CopyAddress(item.text) end
			if item.who and ns.Member(item.who) then ns.Choose(ns.Member(item.who).full) end
		end,
		onDraw = DrawLog,
	})
	function page:Fit()
		local width, height = self:GetWidth() or 600, self:GetHeight() or 400
		DrawLog()
		local sinceHeight = page.since:GetHeight() or 40
		kindBox:ClearAllPoints()
		kindBox:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -(sinceHeight + 10))
		logList:ClearAllPoints()
		logList:SetPoint("TOPLEFT", kindBox, "BOTTOMLEFT", 0, -12)
		logList:Resize(width, height - sinceHeight - 10 - 24 - 12)
	end
end

-- The guild ------------------------------------------------------------------------------------------------------------

-- The next events of the guild's calendar (as the game has them; the calendar asked once).
local askedCalendar = false
local function Events()
	local out = {}
	local calendar = rawget(_G, "C_Calendar")
	if not (calendar and calendar.GetNumGuildEvents) then return out end
	if not askedCalendar and calendar.OpenCalendar then
		askedCalendar = true
		pcall(calendar.OpenCalendar)
	end
	local count = tonumber(Clean(Safe(calendar.GetNumGuildEvents))) or 0
	for index = 1, math.min(count, 6) do
		local info = Safe(calendar.GetGuildEventInfo, index)
		if type(info) == "table" then
			local title, year, month, day = Clean(info.title), tonumber(Clean(info.year)), tonumber(Clean(info.month)), tonumber(Clean(info.monthDay))
			if title and month and day and time and date then
				local at = time({ year = year or tonumber(date("%Y")), month = month, day = day,
					hour = tonumber(Clean(info.hour)) or 0, min = tonumber(Clean(info.minute)) or 0 })
				out[#out + 1] = L.EVENT_LINE:format(date(L.EVENT_DATE, at), title)
			end
		end
	end
	return out
end

local function Counts()
	local players, online, byRank, onlineByRank = 0, 0, {}, {}
	for _, member in ipairs(ns.Members()) do
		if not member.main then players = players + 1 end
		if member.online then online = online + 1 end
		byRank[member.rankIndex] = (byRank[member.rankIndex] or 0) + 1
		if member.online then onlineByRank[member.rankIndex] = (onlineByRank[member.rankIndex] or 0) + 1 end
	end
	return players, online, byRank, onlineByRank
end

local function DrawGuild()
	if not guildPage then return end
	local guild = ns.Guild()
	local width = guildPage:GetWidth() or 600
	local half = math.floor((width - 20) / 2)
	local left, right = guildPage.left, guildPage.right
	-- Left: the message of the day, the information.
	local y = 0
	for _, part in ipairs({ { left.motd, guild.motd }, { left.info, guild.info } }) do
		local box, text = part[1], part[2]
		box.text:SetWidth(half - 16)
		box.text:SetText(text ~= "" and text or Skin.Colorize(L.NOTHING_WRITTEN, "muted"))
		local address = ns.Address(text)
		box.copy:SetShown(address ~= nil)
		local tall = 6 + box.label:GetStringHeight() + 3 + box.text:GetStringHeight() + (address and 32 or 8)
		box:ClearAllPoints()
		box:SetPoint("TOPLEFT", guildPage, "TOPLEFT", 0, -y)
		box:SetSize(half, tall)
		y = y + tall + 10
	end
	left.edit:SetShown(guild.can.motd or guild.can.info)
	left.edit:ClearAllPoints()
	left.edit:SetPoint("TOPLEFT", guildPage, "TOPLEFT", 0, -y)
	-- Right: counted, ranks, events.
	local players, online, byRank, onlineByRank = Counts()
	local lines = {}
	lines[#lines + 1] = L.COUNT_LINE:format(#ns.Members(), players, online)
	lines[#lines + 1] = ""
	lines[#lines + 1] = Skin.Colorize(U.Upper(L.SECTION_RANKS), "kicker")
	for at = 0, 19 do
		local name = guild.ranks[at]
		if name then
			local count = byRank[at] or 0
			lines[#lines + 1] = L.RANK_LINE:format(name, count) .. ((onlineByRank[at] or 0) > 0 and ("  " .. Skin.Colorize(L.RANK_ONLINE:format(onlineByRank[at]), "good")) or "")
		end
	end
	local events = Events()
	lines[#lines + 1] = ""
	lines[#lines + 1] = Skin.Colorize(U.Upper(L.SECTION_EVENTS), "kicker")
	if events[1] then
		for _, line in ipairs(events) do lines[#lines + 1] = line end
	else
		lines[#lines + 1] = Skin.Colorize(L.NO_EVENTS, "muted")
	end
	right.text:SetWidth(width - half - 20 - 16)
	right.text:SetText(table.concat(lines, "\n"))
	right:ClearAllPoints()
	right:SetPoint("TOPLEFT", guildPage, "TOPLEFT", half + 20, 0)
	right:SetSize(width - half - 20, right.text:GetStringHeight() + 30)
end

local function TextBox(parent, label, copyOf)
	local box = Skin.Panel(parent)
	box.label = Skin.Caps(box, label, "kicker")
	box.label:SetPoint("TOPLEFT", box, "TOPLEFT", 8, -6)
	box.text = Skin.Text(box, "GameTooltipText", "text")
	box.text:SetJustifyH("LEFT")
	box.text:SetJustifyV("TOP")
	box.text:SetPoint("TOPLEFT", box.label, "BOTTOMLEFT", 0, -3)
	box.copy = Skin.SmallButton(box, L.COPY_LINK_BUTTON, function() ns.CopyAddress(copyOf()) end, L.COPY_LINK_TIP, 20)
	box.copy:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 8, 6)
	return box
end

local function BuildGuild(page)
	guildPage = page
	page.left = {
		motd = TextBox(page, L.MOTD, function() return ns.Guild().motd end),
		info = TextBox(page, L.GUILD_INFO, function() return ns.Guild().info end),
	}
	page.left.edit = Skin.Button(page, L.EDIT_IN_GAME, function() ns.OpenGameSaid() end)
	Skin.Tooltip(page.left.edit, L.EDIT_TEXTS_TIP)
	if page.left.edit.Fit then page.left.edit:Fit() end
	ns.GameButton(page.left.edit, "WandererGuildGameTexts")
	page.right = Skin.Panel(page)
	page.right.text = Skin.Text(page.right, "GameTooltipText", "text")
	page.right.text:SetJustifyH("LEFT")
	page.right.text:SetJustifyV("TOP")
	page.right.text:SetPoint("TOPLEFT", page.right, "TOPLEFT", 8, -8)
	function page:Fit() DrawGuild() end
end

-- Officers -------------------------------------------------------------------------------------------------------------

local function IdleDays()
	local settings = ns.Settings()
	return tonumber(settings and settings.idleDays) or 30
end

-- The players gone for at least that long: each main once, with its characters and its most recent sight.
function ns.Idle(days)
	local out = {}
	local limit = (days or IdleDays()) * 24
	for _, member in ipairs(ns.Members()) do
		if not member.main then
			local hours = ns.PlayerHours(member)
			if hours and hours >= limit then out[#out + 1] = { member = member, hours = hours } end
		end
	end
	table.sort(out, function(a, b)
		if a.hours ~= b.hours then return a.hours > b.hours end
		return a.member.full < b.member.full
	end)
	return out
end

local idleEntries = {}
local function DrawOfficers()
	if not idleList then return end
	idleEntries = ns.Idle()
	local offset = idleList:Clamp(#idleEntries)
	for index, row in ipairs(idleList.rows) do
		local item = idleEntries[offset + index]
		if item then
			local member = item.member
			local chars = 1 + #(member.alts or {})
			local r, g, b = U.ClassColor(member.class)
			row:Fill({ name = member.name, color = r and { r, g, b } or nil, member = member, tip = { member.name, { member.note, Skin.RGB("soft") } } }, false,
				{ seen = Skin.Colorize(U.AgoWords(item.hours * 3600), item.hours >= 24 * 60 and "bad" or "warn"), rank = Skin.Colorize(member.rank, "label") },
				chars > 1 and L.CHARS_COUNT:format(chars) or nil, "grey")
		else
			row:Fill(nil)
		end
	end
	idleList.empty:SetText(L.IDLE_NONE:format(IdleDays()))
	idleList.empty:SetShown(idleEntries[1] == nil)
	local page = officersPage
	page.count:SetText(L.IDLE_COUNT:format(#idleEntries, IdleDays()))
	local can = ns.Guild().can
	page.inviteTitle:SetShown(can.invite)
	page.inviteField:SetShown(can.invite)
	page.invite:SetShown(can.invite)
end

local function BuildOfficers(page)
	officersPage = page
	page.title = Skin.Caps(page, L.SECTION_IDLE, "kicker")
	page.title:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	idleBox = Skin.Dropdown(page, function()
		local choices = {}
		for _, days in ipairs({ 14, 30, 60, 90 }) do choices[#choices + 1] = { id = days, label = L.IDLE_DAYS:format(days) } end
		return choices
	end, IdleDays, function(id)
		W.ChangeEverywhere(function() if ns.Settings() then ns.Settings().idleDays = id end end)
		DrawOfficers()
	end, L.IDLE_DAYS:format(30), 130, 180)
	idleBox:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -8)
	page.count = Skin.Text(page, "GameTooltipTextSmall", "muted")
	page.count:SetPoint("LEFT", idleBox, "RIGHT", 12, 0)
	idleList = Skin.Table(page, {
		width = 480, rows = 10, most = 40, icon = false, nameTitle = L.COL_PLAYER,
		columns = { { key = "seen", title = L.COL_SEEN, width = 120 }, { key = "rank", title = L.COL_RANK, width = 92, drop = 1 } },
		onClick = function(entry) if entry.member then ns.Choose(entry.member.full) end end,
		onDraw = DrawOfficers,
	})
	idleList:SetPoint("TOPLEFT", idleBox, "BOTTOMLEFT", 0, -12)
	-- Inviting into the guild (the game's own command, on a secure button: Game.lua).
	page.inviteTitle = Skin.Caps(page, L.SECTION_INVITE, "kicker")
	page.inviteField = Skin.CreateInput(page, nil, 48, { hint = L.INVITE_HINT })
	page.invite = Skin.Button(page, L.INVITE_GUILD, function() ns.SecureSaid() end, "main")
	Skin.Tooltip(page.invite, L.INVITE_GUILD_TIP)
	if page.invite.Fit then page.invite:Fit() end
	ns.InviteButton(page.invite, page.inviteField)
	page.hint = Skin.Text(page, "GameTooltipTextSmall", "muted")
	page.hint:SetJustifyH("LEFT")
	page.hint:SetText(L.OFFICERS_HINT)
	function page:Fit()
		local width, height = self:GetWidth() or 600, self:GetHeight() or 400
		local listWidth = math.floor(width * 0.6)
		idleList:Resize(listWidth, height - 18 - 8 - 24 - 12)
		local x = listWidth + 20
		local side = width - x
		page.inviteTitle:ClearAllPoints()
		page.inviteTitle:SetPoint("TOPLEFT", page, "TOPLEFT", x, 0)
		page.inviteField:ClearAllPoints()
		page.inviteField:SetPoint("TOPLEFT", page.inviteTitle, "BOTTOMLEFT", 0, -8)
		page.inviteField:SetWidth(side)
		page.invite:ClearAllPoints()
		page.invite:SetPoint("TOPLEFT", page.inviteField, "BOTTOMLEFT", 0, -8)
		page.hint:ClearAllPoints()
		page.hint:SetPoint("TOPLEFT", page.invite, "BOTTOMLEFT", 0, -16)
		page.hint:SetWidth(side)
		DrawOfficers()
	end
end

-- Init -------------------------------------------------------------------------------------------------------------------

function ns.BuildPages(pages)
	BuildLog(pages.log)
	BuildGuild(pages.guild)
	BuildOfficers(pages.officers)
end

function ns.DrawPage(name)
	if name == "log" then DrawLog()
	elseif name == "guild" then DrawGuild()
	elseif name == "officers" then DrawOfficers() end
end
