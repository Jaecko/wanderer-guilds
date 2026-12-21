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
local guildPage, officersPage, idleList
local kindChosen = ""

-- Web addresses -------------------------------------------------------------------------------------------------------

-- The first web address of a text (the kit's U.FindAddresses), or nil.
function ns.Address(text) return U.FindAddresses(text)[1] end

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
	-- (nothing yet while the roster or the game's log is on its way: the loading screen, never "empty" too soon)
	local waiting = logEntries[1] == nil and (ns.Members()[1] == nil or (ns.GameLogWaiting and ns.GameLogWaiting()))
	logList.empty:SetShown(logEntries[1] == nil and not waiting)
	if waiting then logList.loading:Start(L.LOADING_LOG) else logList.loading:Stop() end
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
	logList.loading = Skin.Loading(logList)
	logList.loading:SetPoint("TOP", logList, "TOP", 0, -50)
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

-- The crafters Wanderer Professions found in the guild this session: "Recipe: names" lines; nil without Professions.
local function Crafters()
	local professions = rawget(_G, "WandererProfessions")
	if type(professions) ~= "table" or type(professions.GuildAnswers) ~= "function" then return nil end
	local lines = {}
	for spell, names in pairs(professions.GuildAnswers() or {}) do
		local who = {}
		for name in pairs(names) do who[#who + 1] = name end
		if who[1] then
			table.sort(who)
			local spellName = C_Spell and C_Spell.GetSpellName and Clean(Safe(C_Spell.GetSpellName, spell)) or tostring(spell)
			lines[#lines + 1] = Skin.Colorize(spellName or tostring(spell), "gold") .. " : " .. table.concat(who, ", ")
		end
	end
	table.sort(lines)
	return lines[1] and table.concat(lines, "\n") or Skin.Colorize(L.CRAFTERS_NONE, "muted")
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
		-- (the roster not read yet: the texts are on their way with it, said so)
		if text == "" and ns.Members()[1] == nil then
			Skin.Waiting(box.text, Skin.Colorize(L.LOADING_ROSTER, "muted"))
		else
			Skin.Waiting(box.text)
			box.text:SetText(text ~= "" and text or Skin.Colorize(L.NOTHING_WRITTEN, "muted"))
		end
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
	if left.edit:IsShown() then y = y + left.edit:GetHeight() + 12 end
	-- The guild's crafters found with Wanderer Professions this session (its "Guild?" on a recipe).
	local crafters = Crafters()
	-- The dungeons members have quests in (shared with the guild): the most wanted first.
	local places = {}
	for area, count in pairs(ns.QuestPlaces()) do places[#places + 1] = { name = U.AreaName(area) or "?", count = count } end
	table.sort(places, function(a, b) if a.count ~= b.count then return a.count > b.count end return a.name < b.name end)
	local wanted = {}
	for at = 1, math.min(8, #places) do wanted[#wanted + 1] = L.WANTED_LINE:format(places[at].name, places[at].count) end
	left.wanted:SetShown(ns.Sharing() or places[1] ~= nil)
	if left.wanted:IsShown() then
		left.wanted.text:SetWidth(half - 16)
		left.wanted.text:SetText(wanted[1] and table.concat(wanted, "\n") or Skin.Colorize(L.WANTED_NONE, "muted"))
		local tall = 6 + left.wanted.label:GetStringHeight() + 3 + left.wanted.text:GetStringHeight() + 8
		left.wanted:ClearAllPoints()
		left.wanted:SetPoint("TOPLEFT", guildPage, "TOPLEFT", 0, -y)
		left.wanted:SetSize(half, tall)
		y = y + tall + 10
	end
	left.crafters:SetShown(crafters ~= nil)
	if crafters then
		left.crafters.text:SetWidth(half - 16)
		left.crafters.text:SetText(crafters)
		local tall = 6 + left.crafters.label:GetStringHeight() + 3 + left.crafters.text:GetStringHeight() + 8
		left.crafters:ClearAllPoints()
		left.crafters:SetPoint("TOPLEFT", guildPage, "TOPLEFT", 0, -y)
		left.crafters:SetSize(half, tall)
	end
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
	-- The guild's hours, as seen while you played.
	local hours, best, most = ns.Hours()
	lines[#lines + 1] = ""
	lines[#lines + 1] = Skin.Colorize(U.Upper(L.SECTION_HOURS), "kicker")
	lines[#lines + 1] = best and L.HOURS_BEST:format(best, math.floor(most + 0.5)) or Skin.Colorize(L.HOURS_NONE, "muted")
	local inner = width - half - 20 - 16
	right.text:SetWidth(inner)
	right.text:SetText(table.concat(lines, "\n"))
	local textHeight = right.text:GetStringHeight()
	-- (a small bar for each hour of the day, the busiest the tallest; 0 h, 6 h, 12 h, 18 h written under)
	local barWidth = math.max(3, math.floor((inner - 23 * 2) / 24))
	for hour = 0, 23 do
		local bar = right.bars[hour + 1]
		local value = hours[hour]
		bar:SetShown(best ~= nil)
		bar:ClearAllPoints()
		bar:SetPoint("BOTTOMLEFT", right, "TOPLEFT", 8 + hour * (barWidth + 2), -(8 + textHeight + 10 + 40))
		bar:SetSize(barWidth, math.max(1, value and most and most > 0 and math.floor(40 * value / most) or 1))
		bar:SetColorTexture(Skin.RGB(hour == best and "gold" or "label", value and 0.85 or 0.2))
	end
	for index, label in ipairs(right.hourLabels) do
		label:SetShown(best ~= nil)
		label:ClearAllPoints()
		label:SetPoint("TOPLEFT", right, "TOPLEFT", 8 + (index - 1) * 6 * (barWidth + 2), -(8 + textHeight + 10 + 40 + 3))
	end
	right:ClearAllPoints()
	right:SetPoint("TOPLEFT", guildPage, "TOPLEFT", half + 20, 0)
	right:SetSize(width - half - 20, textHeight + 30 + (best and 62 or 0))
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
	ns.GameButton(page.left.edit, "WandererGuildsGameTexts")
	page.right = Skin.Panel(page)
	page.right.text = Skin.Text(page.right, "GameTooltipText", "text")
	page.right.text:SetJustifyH("LEFT")
	page.right.text:SetJustifyV("TOP")
	page.right.text:SetPoint("TOPLEFT", page.right, "TOPLEFT", 8, -8)
	page.right.bars, page.right.hourLabels = {}, {}
	for hour = 1, 24 do page.right.bars[hour] = page.right:CreateTexture(nil, "ARTWORK") end
	for index, hour in ipairs({ 0, 6, 12, 18 }) do
		local label = Skin.Text(page.right, "GameTooltipTextSmall", "muted")
		label:SetText(L.HOUR_SHORT:format(hour))
		page.right.hourLabels[index] = label
	end
	page.left.wanted = Skin.Panel(page)
	page.left.wanted.label = Skin.Caps(page.left.wanted, L.SECTION_WANTED, "kicker")
	page.left.wanted.label:SetPoint("TOPLEFT", page.left.wanted, "TOPLEFT", 8, -6)
	page.left.wanted.text = Skin.Text(page.left.wanted, "GameTooltipText", "text")
	page.left.wanted.text:SetJustifyH("LEFT")
	page.left.wanted.text:SetPoint("TOPLEFT", page.left.wanted.label, "BOTTOMLEFT", 0, -3)
	Skin.Tooltip(page.left.wanted, L.WANTED_TIP)
	page.left.crafters = Skin.Panel(page)
	page.left.crafters.label = Skin.Caps(page.left.crafters, L.SECTION_CRAFTERS, "kicker")
	page.left.crafters.label:SetPoint("TOPLEFT", page.left.crafters, "TOPLEFT", 8, -6)
	page.left.crafters.text = Skin.Text(page.left.crafters, "GameTooltipText", "text")
	page.left.crafters.text:SetJustifyH("LEFT")
	page.left.crafters.text:SetPoint("TOPLEFT", page.left.crafters.label, "BOTTOMLEFT", 0, -3)
	Skin.Tooltip(page.left.crafters, L.CRAFTERS_TIP)
	function page:Fit() DrawGuild() end
end

-- Officers -------------------------------------------------------------------------------------------------------------
-- One list at a time, chosen in a menu: the players away (all their characters counted together), those waiting at the
-- lowest rank since they arrived (as Wanderer saw it), your blacklist. Each can be copied as text. Nothing is done on
-- its own: a click opens the member's card, ranks and departures stay your choice.

local mode = "idle"
local officerEntries = {}

local function Days(key, default)
	local settings = ns.Settings()
	return tonumber(settings and settings[key]) or default
end
local function IdleDays() return Days("idleDays", 30) end
local function PromoteDays() return Days("promoteDays", 14) end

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

-- Those at the lowest rank who arrived at least that many days ago (an arrival Wanderer saw: the others are not known).
function ns.ToPromote(days)
	local lowest = -1
	for at in pairs(ns.Guild().ranks) do lowest = math.max(lowest, at) end
	local out, known = {}, ns.GuildData().known
	local limit = (time and time() or 0) - (days or PromoteDays()) * 86400
	for _, member in ipairs(ns.Members()) do
		local seen = known[member.full]
		if member.rankIndex == lowest and lowest > 0 and seen and seen.joined and seen.joined <= limit then
			out[#out + 1] = { member = member, joined = seen.joined }
		end
	end
	table.sort(out, function(a, b) return a.joined < b.joined end)
	return out
end

local function Gather()
	if mode == "promote" then return ns.ToPromote() end
	if mode == "banned" then
		local out = {}
		for _, item in ipairs(ns.BannedList()) do out[#out + 1] = { banned = item } end
		return out
	end
	return ns.Idle()
end

local function Count()
	if mode == "promote" then return L.PROMOTE_COUNT:format(#officerEntries, PromoteDays()) end
	if mode == "banned" then return U.Plural(#officerEntries, L.BANNED_COUNT_ONE, L.BANNED_COUNT) end
	return L.IDLE_COUNT:format(#officerEntries, IdleDays())
end

local function DrawOfficers()
	if not idleList then return end
	officerEntries = Gather()
	local offset = idleList:Clamp(#officerEntries)
	local now = time and time() or 0
	for index, row in ipairs(idleList.rows) do
		local item = officerEntries[offset + index]
		if item and item.banned then
			local banned = item.banned
			row:Fill({ name = banned.name, color = Skin.COLORS.bad, banned = banned, tip = { banned.name, { banned.reason ~= "" and banned.reason or L.NO_REASON, Skin.RGB("soft") },
				{ L.BANNED_ROW_KEYS, Skin.RGB("muted") } } }, false,
				{ seen = Skin.Colorize(U.AgoWords(math.max(60, now - (banned.t or now))), "muted"), rank = Skin.Colorize(banned.reason, "label") })
		elseif item then
			local member = item.member
			local chars = 1 + #(member.alts or {})
			local r, g, b = U.ClassColor(member.class)
			local when = item.hours and Skin.Colorize(U.AgoWords(item.hours * 3600), item.hours >= 24 * 60 and "bad" or "warn")
				or Skin.Colorize(U.AgoWords(math.max(60, now - item.joined)), "soft")
			row:Fill({ name = member.name, color = r and { r, g, b } or nil, member = member, tip = { member.name, { member.note, Skin.RGB("soft") } } }, false,
				{ seen = when, rank = Skin.Colorize(member.rank, "label") }, chars > 1 and L.CHARS_COUNT:format(chars) or nil, "grey")
		else
			row:Fill(nil)
		end
	end
	local Caps = (Skin.GameWindows and Skin.GameWindows()) and tostring or U.Upper
	idleList.titles[1]:SetText(Caps(mode == "promote" and L.COL_ARRIVED or mode == "banned" and L.COL_ADDED or L.COL_SEEN))
	idleList.titles[2]:SetText(Caps(mode == "banned" and L.COL_REASON or L.COL_RANK))
	idleList.empty:SetText(mode == "promote" and L.PROMOTE_NONE:format(PromoteDays()) or mode == "banned" and L.BANNED_NONE or L.IDLE_NONE:format(IdleDays()))
	local waiting = officerEntries[1] == nil and mode ~= "banned" and ns.Members()[1] == nil
	idleList.empty:SetShown(officerEntries[1] == nil and not waiting)
	if waiting then idleList.loading:Start(L.LOADING_ROSTER) else idleList.loading:Stop() end
	local page = officersPage
	page.count:SetText(Count())
	page.days:SetShown(mode ~= "banned")
	-- (the menus' words as the list now is: a mode chosen elsewhere, the days of that mode)
	if page.mode.Refresh then page.mode:Refresh() end
	if page.days.Refresh then page.days:Refresh() end
	local can = ns.Guild().can
	page.inviteTitle:SetShown(can.invite)
	page.inviteField:SetShown(can.invite)
	page.invite:SetShown(can.invite)
	page.hint:SetText(mode == "banned" and L.BANNED_HINT or L.OFFICERS_HINT)
end

-- The list shown, as lines to paste.
local function CopyOfficers()
	local lines = {}
	for _, item in ipairs(officerEntries) do
		if item.banned then
			lines[#lines + 1] = item.banned.name .. "\t" .. (item.banned.reason or "")
		else
			local member = item.member
			lines[#lines + 1] = table.concat({ member.name, member.level, member.className, member.rank,
				item.hours and U.AgoWords(item.hours * 3600) or (date and date(L.DATE_FORMAT, item.joined) or ""), 1 + #(member.alts or {}) }, "\t")
		end
	end
	Skin.ShowCopy(L.COPY_LIST_PROMPT:format(#lines), table.concat(lines, "\n"))
end

-- A player added to the blacklist: a name, then your reason.
function ns.AskBan(name)
	local function Reason(who)
		who = strtrim(who or "")
		if who == "" then return end
		Skin.AskText(L.BAN_REASON_ASK:format(ns.Short(who)), "", function(reason) ns.Ban(who, reason) end, 120, true)
	end
	if name then return Reason(name) end
	Skin.AskText(L.BAN_NAME_ASK, "", Reason, 48)
end

local function BuildOfficers(page)
	officersPage = page
	page.mode = Skin.Dropdown(page, function()
		return { { id = "idle", label = L.MODE_IDLE }, { id = "promote", label = L.MODE_PROMOTE }, { id = "banned", label = L.MODE_BANNED } }
	end, function() return mode end, function(id)
		mode = id
		idleList.offset = 0
		DrawOfficers()
	end, L.MODE_IDLE, 170, 240)
	page.mode:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	page.days = Skin.Dropdown(page, function()
		local choices = {}
		for _, days in ipairs(mode == "promote" and { 7, 14, 30, 60 } or { 14, 30, 60, 90 }) do choices[#choices + 1] = { id = days, label = L.IDLE_DAYS:format(days) } end
		return choices
	end, function() return mode == "promote" and PromoteDays() or IdleDays() end, function(id)
		local key = mode == "promote" and "promoteDays" or "idleDays"
		W.ChangeEverywhere(function() if ns.Settings() then ns.Settings()[key] = id end end)
		DrawOfficers()
	end, L.IDLE_DAYS:format(30), 150, 200)
	page.days:SetPoint("LEFT", page.mode, "RIGHT", 8, 0)
	page.count = Skin.Text(page, "GameTooltipTextSmall", "muted")
	page.count:SetPoint("TOPLEFT", page.mode, "BOTTOMLEFT", 2, -8)
	idleList = Skin.Table(page, {
		width = 480, rows = 10, most = 40, icon = false, nameTitle = L.COL_PLAYER,
		columns = { { key = "seen", title = L.COL_SEEN, width = 120 }, { key = "rank", title = L.COL_RANK, width = 110, drop = 1 } },
		onClick = function(entry)
			if entry.banned then
				return Skin.Ask(L.UNBAN_ASK:format(entry.banned.name), function() ns.Unban(entry.banned.name) end)
			end
			if entry.member then ns.Choose(entry.member.full) end
		end,
		onDraw = DrawOfficers,
	})
	idleList.loading = Skin.Loading(idleList)
	idleList.loading:SetPoint("TOP", idleList, "TOP", 0, -50)
	idleList:SetPoint("TOPLEFT", page.count, "BOTTOMLEFT", -2, -10)
	page.copy = Skin.SmallButton(page, L.COPY_LIST, CopyOfficers, L.COPY_LIST_TIP, 20)
	page.copy:SetPoint("TOPRIGHT", idleList, "BOTTOMRIGHT", 0, -2)
	-- Inviting into the guild (the game's own command, on a secure button: Game.lua).
	page.inviteTitle = Skin.Caps(page, L.SECTION_INVITE, "kicker")
	page.inviteField = Skin.CreateInput(page, nil, 48, { hint = L.INVITE_HINT })
	page.invite = Skin.Button(page, L.INVITE_GUILD, function() ns.InviteSaid(page.inviteField) end, "main")
	Skin.Tooltip(page.invite, L.INVITE_GUILD_TIP)
	if page.invite.Fit then page.invite:Fit() end
	ns.InviteButton(page.invite, page.inviteField)
	ns.InviteField = function() return page.inviteField end -- (tests, the layout scenes)
	page.ban = Skin.SmallButton(page, L.BAN_ADD, function() ns.AskBan() end, L.BAN_ADD_TIP, 24)
	page.hint = Skin.Text(page, "GameTooltipTextSmall", "muted")
	page.hint:SetJustifyH("LEFT")
	function page:Fit()
		local width, height = self:GetWidth() or 600, self:GetHeight() or 400
		local listWidth = math.floor(width * 0.6)
		idleList:Resize(listWidth, height - 24 - 8 - 14 - 10 - 26)
		local x = listWidth + 20
		local side = width - x
		page.inviteTitle:ClearAllPoints()
		page.inviteTitle:SetPoint("TOPLEFT", page, "TOPLEFT", x, 0)
		page.inviteField:ClearAllPoints()
		page.inviteField:SetPoint("TOPLEFT", page.inviteTitle, "BOTTOMLEFT", 0, -8)
		page.inviteField:SetWidth(side)
		page.invite:ClearAllPoints()
		page.invite:SetPoint("TOPLEFT", page.inviteField, "BOTTOMLEFT", 0, -8)
		page.ban:ClearAllPoints()
		page.ban:SetPoint("TOPLEFT", page.invite, "BOTTOMLEFT", 0, -16)
		page.hint:ClearAllPoints()
		page.hint:SetPoint("TOPLEFT", page.ban, "BOTTOMLEFT", 0, -14)
		page.hint:SetWidth(side)
		DrawOfficers()
	end
end
function ns.OfficersMode(name) mode = name if officersPage then DrawOfficers() end end -- (tests, the layout scenes)

-- Init -------------------------------------------------------------------------------------------------------------------

function ns.BuildPages(pages)
	BuildLog(pages.log)
	BuildGuild(pages.guild)
	BuildOfficers(pages.officers)
end

function ns.DrawPage(name)
	if name == "log" then DrawLog()
	elseif name == "guild" then DrawGuild()
	elseif name == "officers" then DrawOfficers()
	elseif name == "raids" then ns.DrawRaids()
	elseif name == "bank" then ns.DrawBank() end
end
