local _, ns = ...
local L = ns.L

-- The members: on the left one list, those online first (by rank, with where they are), then those offline (by how
-- long ago they were seen, in the warning colour after a week, red after a month); each one's public note whole under
-- the name. A search reads names, notes, zones, classes and ranks, or a span of levels ("40-50"); a rank, a class,
-- the offline shown or not. Every column sorts. The list never jumps: while the mouse is over it, its order waits.
-- On the right, the member chosen: notes (public, officer's when your rank reads them, your own), rank, arrival
-- as Wanderer saw it, the player's other characters, and what you can do (whisper, invite, your note; a rank up or
-- down when yours allows it). Shift+click: the name in the chat. Right click: a menu of the same.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Clean, Safe = U and U.Clean, U and U.Safe

local LIST_SHARE = 0.57 -- of the page's width, for the list
local GAP = 18
local TOOLS = 34 -- the search's line

local page, list, card, search, rankBox, classBox, offlineCheck
local query, rankChosen, classChosen = "", -1, ""
local sortBy, descending -- nil: online by rank, offline by last seen
local entries = {}
local chosen -- the full name of the member shown on the right
local frozen -- the order kept while the mouse is over the list
local regather -- a sort asked over the list: sorted at once all the same

local function Settings() return ns.Settings() end

function ns.CardMember() return chosen and ns.Member(chosen) or nil end

-- Your note on someone: kept by Wanderer Chat with its name card when it is there, else by Guild.
local function MyNote(member)
	local chat = rawget(_G, "WandererChat")
	if type(chat) == "table" and type(chat.Note) == "function" then return chat.Note(member.full, member.guid) end
	local notes = ns.OwnNotes()
	return (member.guid and notes[member.guid]) or notes[member.full]
end
ns.MyNote = MyNote
local function SetMyNote(member, text)
	text = text and strtrim(text) or ""
	local chat = rawget(_G, "WandererChat")
	if type(chat) == "table" and type(chat.SetNote) == "function" then return chat.SetNote(member.full, member.guid, text) end
	local notes = ns.OwnNotes()
	notes[member.full] = nil
	notes[member.guid or member.full] = text ~= "" and text or nil
end

function ns.AskMyNote(member)
	if not member then return end
	Skin.AskText(L.MY_NOTE_ASK:format(member.name), MyNote(member) or "", function(text)
		SetMyNote(member, text)
		ns.DrawSoon()
	end, 200, true)
end

-- Actions ----------------------------------------------------------------------------------------------------------

function ns.Whisper(member)
	if not member then return end
	local util = rawget(_G, "ChatFrameUtil")
	local tell = rawget(_G, "ChatFrame_SendTell") or (util and util.SendTell)
	if tell then return Safe(tell, member.full) end
	U.ChatInsert("/w " .. member.full .. " ")
end

function ns.InviteToGroup(member)
	if not member then return end
	Safe(C_PartyInfo and C_PartyInfo.InviteUnit or rawget(_G, "InviteUnit"), member.full)
end

function ns.CopyName(member)
	if member then Skin.ShowCopy(L.COPY_NAME, member.full) end
end

function ns.AskMain(member)
	if not member then return end
	local now = member.main and member.main.full or ""
	Skin.AskText(L.MAIN_ASK:format(member.name), now, function(text)
		text = strtrim(text or "")
		if text == "" then return ns.SetMain(member.full, false) end
		local main = ns.Member(text)
		if not main or main == member then return W.Print(L.MAIN_UNKNOWN:format(text)) end
		ns.SetMain(member.full, main.full)
	end, 60, true)
end

-- The list ----------------------------------------------------------------------------------------------------------

-- A search's words found in a member: names, notes (the officer's when you read them), zone, class, rank; or "40-50".
local function Matches(member, folded, low, high)
	if low then return member.level >= low and member.level <= high end
	if folded == "" then return true end
	local can = ns.Guild().can
	local hay = table.concat({ member.name, member.note, can.viewOfficer and member.officerNote or "", member.zone, member.className, member.rank }, " ")
	return U.Fold(hay):find(folded, 1, true) ~= nil
end

local function Before(a, b)
	local key = sortBy
	if key == "name" then
		if a.name ~= b.name then return a.name < b.name end
	elseif key == "level" then
		if a.level ~= b.level then return a.level > b.level end
	elseif key == "rank" then
		if a.rankIndex ~= b.rankIndex then return a.rankIndex < b.rankIndex end
	elseif key == "where" then
		if a.online then
			if a.zone ~= b.zone then return a.zone < b.zone end
		elseif (a.hours or 1e9) ~= (b.hours or 1e9) then
			return (a.hours or 1e9) < (b.hours or 1e9)
		end
	elseif a.online then
		if a.rankIndex ~= b.rankIndex then return a.rankIndex < b.rankIndex end
	elseif (a.hours or 1e9) ~= (b.hours or 1e9) then
		return (a.hours or 1e9) < (b.hours or 1e9)
	end
	return a.full < b.full
end

local function Sorted(group)
	table.sort(group, function(a, b)
		if descending then return Before(b, a) end
		return Before(a, b)
	end)
	return group
end

local function Gather()
	local settings = Settings() or {}
	local folded = U.Fold(strtrim(query or ""))
	local low, high = folded:match("^(%d+)%s*%-%s*(%d+)$")
	low, high = tonumber(low), tonumber(high)
	if not low then
		local one = tonumber(folded:match("^(%d+)$"))
		if one then low, high = one, one end
	end
	local online, offline = {}, {}
	for _, member in ipairs(ns.Members()) do
		if Matches(member, folded, low, high) and (rankChosen < 0 or member.rankIndex == rankChosen) and (classChosen == "" or member.class == classChosen) then
			if member.online then online[#online + 1] = member
			elseif settings.showOffline ~= false or folded ~= "" then offline[#offline + 1] = member end
		end
	end
	local out = {}
	if online[1] then
		out[#out + 1] = { header = L.GROUP_ONLINE:format(#online) }
		for _, member in ipairs(Sorted(online)) do out[#out + 1] = { member = member } end
	end
	if offline[1] then
		out[#out + 1] = { header = L.GROUP_OFFLINE:format(#offline) }
		for _, member in ipairs(Sorted(offline)) do out[#out + 1] = { member = member } end
	end
	local hidden = 0
	if settings.showOffline == false and folded == "" then
		for _, member in ipairs(ns.Members()) do if not member.online then hidden = hidden + 1 end end
	end
	return out, hidden
end

-- A row's note under its name, the name lifted a little.
local function Dress(row)
	if row.note then return end
	row.note = Skin.Text(row, "GameTooltipTextSmall", "muted")
	row.note:SetJustifyH("LEFT")
	if row.note.SetWordWrap then row.note:SetWordWrap(false) end
	row.note:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -1)
	row.note:SetPoint("RIGHT", row.name, "RIGHT", 0, 0)
end

local function Lift(row, by)
	for at = 1, row.name:GetNumPoints() do
		local point, relative, relativePoint, x, y = row.name:GetPoint(at)
		if point then row.name:SetPoint(point, relative, relativePoint, x, (y or 0) + by) end
	end
end

local function MemberTip(member)
	local lines = { ns.Named(member.full, member.class) }
	lines[#lines + 1] = { L.LEVEL_CLASS:format(member.level, member.className), Skin.RGB("soft") }
	local where, tone = ns.Where(member)
	lines[#lines + 1] = { where, Skin.RGB(tone == "good" and "good" or tone == "bad" and "bad" or tone == "warn" and "warn" or "soft") }
	if member.note ~= "" then lines[#lines + 1] = { L.PUBLIC_NOTE .. ": " .. member.note, Skin.RGB("text") } end
	if ns.Guild().can.viewOfficer and member.officerNote ~= "" then lines[#lines + 1] = { L.OFFICER_NOTE .. ": " .. member.officerNote, Skin.RGB("text") } end
	local mine = MyNote(member)
	if mine then lines[#lines + 1] = { L.MY_NOTE .. ": " .. mine, Skin.RGB("kicker") } end
	lines[#lines + 1] = { L.ROW_KEYS, Skin.RGB("muted") }
	return lines
end

local function Color(member)
	local r, g, b = U.ClassColor(member.class)
	if not r then return Skin.COLORS.text end
	if member.online then return { r, g, b } end
	-- (offline: the class colour, quieter)
	return { r * 0.7 + 0.1, g * 0.7 + 0.1, b * 0.7 + 0.1 }
end

local function DrawList()
	if not list then return end
	local offset = list:Clamp(#entries)
	for index, row in ipairs(list.rows) do
		Dress(row)
		local entry = entries[offset + index]
		local member = entry and entry.member
		if member then
			local name = member.name
			if member.status == 1 then name = name .. "  " .. Skin.Colorize(L.AWAY, "muted")
			elseif member.status == 2 then name = name .. "  " .. Skin.Colorize(L.BUSY, "muted") end
			if member.alts then name = name .. "  " .. Skin.Colorize("+" .. #member.alts, "label") end
			local where, tone = ns.Where(member)
			local role = tone == "good" and "soft" or tone == "bad" and "bad" or tone == "warn" and "warn" or "muted"
			row:Fill({ name = name, color = Color(member), member = member, tip = MemberTip(member) }, member.full == chosen,
				{ level = Skin.Colorize(tostring(member.level), "soft"), where = Skin.Colorize(where, role), rank = Skin.Colorize(member.rank, "label") })
			local under = member.note
			if under == "" and member.main then under = L.ALT_OF:format(member.main.name) end
			row.note:SetText(under)
			row.note:SetShown(under ~= "")
			if under ~= "" then Lift(row, math.floor(6 * math.max(1, Skin.TextScale()) + 0.5)) end
		else
			row:Fill(entry and { header = entry.header } or nil)
			row.note:Hide()
		end
	end
	list.empty:SetShown(entries[1] == nil)
end

-- The card --------------------------------------------------------------------------------------------------------

local function Box(parent, label)
	local box = Skin.Panel(parent)
	box.label = Skin.Caps(box, label)
	box.label:SetPoint("TOPLEFT", box, "TOPLEFT", 8, -6)
	box.text = Skin.Text(box, "GameTooltipText", "text")
	box.text:SetJustifyH("LEFT")
	box.text:SetJustifyV("TOP")
	box.text:SetPoint("TOPLEFT", box.label, "BOTTOMLEFT", 0, -3)
	return box
end

local function Line(parent)
	local line = CreateFrame("Frame", nil, parent)
	line.key = Skin.Text(line, "GameTooltipText", "label")
	line.key:SetJustifyH("LEFT")
	line.key:SetPoint("TOPLEFT")
	line.value = Skin.Text(line, "GameTooltipText", "text")
	line.value:SetJustifyH("LEFT")
	line.value:SetJustifyV("TOP")
	return line
end

local function BuildCard(parent)
	card = CreateFrame("Frame", nil, parent)
	-- (a window made very low: what does not fit is cut at the card's foot, the actions on top always seen)
	card:SetClipsChildren(true)
	card.name = Skin.Text(card, "GameFontNormalLarge", "gold")
	card.name:SetJustifyH("LEFT")
	card.name:SetPoint("TOPLEFT", card, "TOPLEFT", 0, 0)
	card.sub = Skin.Text(card, "GameTooltipTextSmall", "soft")
	card.sub:SetJustifyH("LEFT")
	card.sub:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
	card.notesTitle = Skin.Caps(card, L.SECTION_NOTES, "kicker")
	card.boxes = { public = Box(card, L.PUBLIC_NOTE), officer = Box(card, L.OFFICER_NOTE), mine = Box(card, L.MY_NOTE_LONG) }
	card.guildTitle = Skin.Caps(card, L.SECTION_IN_GUILD, "kicker")
	card.lines = { rank = Line(card), joined = Line(card), chars = Line(card) }
	card.lines.rank.key:SetText(L.LINE_RANK)
	card.lines.joined.key:SetText(L.LINE_JOINED)
	card.lines.chars.key:SetText(L.LINE_CHARACTERS)
	local function Current() return ns.CardMember() end
	card.whisper = Skin.SmallButton(card, L.WHISPER, function() ns.Whisper(Current()) end, nil, 24)
	card.invite = Skin.SmallButton(card, L.INVITE, function() ns.InviteToGroup(Current()) end, nil, 24)
	card.note = Skin.SmallButton(card, L.MY_NOTE_BUTTON, function() ns.AskMyNote(Current()) end, nil, 24)
	card.mainLink = Skin.SmallButton(card, L.MAIN_BUTTON, function() ns.AskMain(Current()) end, L.MAIN_TIP, 24)
	-- (by the game's own commands, on a secure button laid over ours: Game.lua)
	card.up = Skin.SmallButton(card, L.RANK_UP, function() ns.SecureSaid() end, L.RANK_UP_TIP, 24)
	card.down = Skin.SmallButton(card, L.RANK_DOWN, function() ns.SecureSaid() end, L.RANK_DOWN_TIP, 24)
	ns.RankButton(card.up, true)
	ns.RankButton(card.down, false)
	card.game = Skin.SmallButton(card, L.EDIT_IN_GAME, function() ns.OpenGameSaid() end, L.EDIT_IN_GAME_TIP, 24)
	ns.GameButton(card.game, "WandererGuildGameCard")
	card.empty = Skin.Text(card, "GameTooltipText", "muted")
	card.empty:SetPoint("TOPLEFT", card, "TOPLEFT", 0, -4)
	card.empty:SetJustifyH("LEFT")
	card.empty:SetText(L.CARD_EMPTY)
	for _, button in ipairs({ card.whisper, card.invite, card.note, card.mainLink, card.up, card.down, card.game }) do
		if button.Fit then button:Fit() end
	end
end

local function DrawCard()
	if not card then return end
	local member = ns.CardMember()
	local width = card:GetWidth() or 300
	local shown = member ~= nil
	card.empty:SetShown(not shown)
	card.empty:SetWidth(width)
	for _, piece in ipairs({ card.name, card.sub, card.notesTitle, card.guildTitle, card.whisper, card.invite, card.note, card.mainLink }) do piece:SetShown(shown) end
	for _, box in pairs(card.boxes) do box:SetShown(shown) end
	for _, line in pairs(card.lines) do line:SetShown(shown) end
	card.up:SetShown(false)
	card.down:SetShown(false)
	card.game:SetShown(false)
	if not member then return end
	local can = ns.Guild().can
	local r, g, b = U.ClassColor(member.class)
	card.name:SetText(member.name)
	if r then card.name:SetTextColor(r, g, b) else card.name:SetTextColor(Skin.RGB("gold")) end
	card.name:SetWidth(width)
	local where, tone = ns.Where(member)
	local state = member.online and Skin.Colorize(L.ONLINE_AT:format(where), "good") or Skin.Colorize(L.SEEN_AT:format(where), tone == "bad" and "bad" or tone == "warn" and "warn" or "soft")
	card.sub:SetText(L.LEVEL_CLASS:format(member.level, member.className) .. "   " .. state)
	card.sub:SetWidth(width)
	-- What you can do first (always in sight): for everyone, then what your rank allows.
	local self = member.full == ns.MyFull()
	card.whisper:SetShown(member.online and not self)
	card.invite:SetShown(member.online and not self)
	card.up:SetShown(can.promote and not self and member.rankIndex > 1)
	card.down:SetShown(can.demote and not self and member.rankIndex > 0)
	card.game:SetShown(can.editPublic or can.editOfficer or can.remove)
	local y = -(card.name:GetStringHeight() + card.sub:GetStringHeight() + 14)
	local used = Skin.Flow(card, { card.whisper, card.invite, card.note, card.mainLink, card.up, card.down, card.game }, 0, -y, width, 6, 6)
	y = y - used - 14
	-- Notes: each box as tall as its words.
	card.notesTitle:ClearAllPoints()
	card.notesTitle:SetPoint("TOPLEFT", card, "TOPLEFT", 0, y)
	y = y - 18
	local mine = MyNote(member)
	local texts = {
		{ card.boxes.public, member.note ~= "" and member.note or Skin.Colorize(L.NO_NOTE, "muted"), true },
		{ card.boxes.officer, member.officerNote ~= "" and member.officerNote or Skin.Colorize(L.NO_NOTE, "muted"), can.viewOfficer },
		{ card.boxes.mine, mine or Skin.Colorize(L.NO_MY_NOTE, "muted"), true },
	}
	for _, item in ipairs(texts) do
		local box, text, show = item[1], item[2], item[3]
		box:SetShown(show and true or false)
		if show then
			box.text:SetWidth(width - 16)
			box.text:SetText(text)
			local tall = 6 + box.label:GetStringHeight() + 3 + box.text:GetStringHeight() + 7
			box:ClearAllPoints()
			box:SetPoint("TOPLEFT", card, "TOPLEFT", 0, y)
			box:SetSize(width, tall)
			y = y - tall - 6
		end
	end
	-- In the guild: rank, arrival, characters.
	y = y - 6
	card.guildTitle:ClearAllPoints()
	card.guildTitle:SetPoint("TOPLEFT", card, "TOPLEFT", 0, y)
	y = y - 18
	local ranks = 0
	for _ in pairs(ns.Guild().ranks) do ranks = ranks + 1 end
	local known = ns.GuildData().known[member.full]
	local joined = known and known.joined and date and date(L.DATE_FORMAT, known.joined) or nil
	local chars = {}
	local main = ns.Player(member)
	chars[#chars + 1] = ns.Named(main.full, main.class) .. (main == member and "" or " " .. Skin.Colorize(L.MAIN_WORD, "muted"))
	for _, alt in ipairs(main.alts or {}) do chars[#chars + 1] = ns.Named(alt.full, alt.class) end
	local values = {
		rank = ranks > 0 and L.RANK_OF:format(member.rank, member.rankIndex + 1, ranks) or member.rank,
		joined = joined and L.JOINED_SEEN:format(joined) or Skin.Colorize(L.JOINED_BEFORE, "muted"),
		chars = #chars > 1 and table.concat(chars, ", ") or Skin.Colorize(L.ONE_CHARACTER, "muted"),
	}
	local keyWidth = 0
	for _, line in pairs(card.lines) do keyWidth = math.max(keyWidth, U.Measure(line.key, "GetStringWidth", 90)) end
	keyWidth = keyWidth + 12
	for _, key in ipairs({ "rank", "joined", "chars" }) do
		local line = card.lines[key]
		line.value:ClearAllPoints()
		line.value:SetPoint("TOPLEFT", line, "TOPLEFT", keyWidth, 0)
		line.value:SetWidth(math.max(60, width - keyWidth))
		line.value:SetText(values[key])
		local tall = math.max(line.key:GetStringHeight(), line.value:GetStringHeight())
		line:ClearAllPoints()
		line:SetPoint("TOPLEFT", card, "TOPLEFT", 0, y)
		line:SetSize(width, tall)
		y = y - tall - 4
	end
	-- (the buttons moved under a secure one laid over them: it follows, or goes)
	ns.PlaceOverlays()
end

-- The page ------------------------------------------------------------------------------------------------------------

function ns.Choose(full)
	chosen = full
	if ns.ShowTab then ns.ShowTab("members") end
	ns.DrawSoon()
end

local function Clicked(entry, mouse)
	local member = entry and entry.member
	if not member then return end
	if mouse == "RightButton" then
		return U.Menu(list, function(_, root)
			root:CreateTitle(member.name)
			if member.online then
				root:CreateButton(L.WHISPER, function() ns.Whisper(member) end)
				root:CreateButton(L.INVITE, function() ns.InviteToGroup(member) end)
			end
			root:CreateButton(L.MY_NOTE_BUTTON, function() ns.AskMyNote(member) end)
			root:CreateButton(L.MAIN_BUTTON, function() ns.AskMain(member) end)
			root:CreateButton(L.COPY_NAME, function() ns.CopyName(member) end)
		end, true)
	end
	if Clean(Safe(IsShiftKeyDown)) then return U.ChatInsert(member.full) end
	chosen = member.full ~= chosen and member.full or nil
	ns.DrawSoon()
end

local function Rank()
	local choices = { { id = -1, label = L.EVERY_RANK } }
	local ranks = ns.Guild().ranks
	for at = 0, 19 do
		if ranks[at] then choices[#choices + 1] = { id = at, label = ranks[at] } end
	end
	return choices
end

local function Classes()
	local choices, seen = { { id = "", label = L.EVERY_CLASS } }, {}
	for _, member in ipairs(ns.Members()) do
		if member.class and not seen[member.class] then
			seen[member.class] = true
			choices[#choices + 1] = { id = member.class, label = member.className ~= "" and member.className or member.class }
		end
	end
	table.sort(choices, function(a, b)
		if a.id == "" or b.id == "" then return a.id == "" end
		return a.label < b.label
	end)
	return choices
end

function ns.BuildMembers(frame)
	page = frame
	search = Skin.CreateInput(page, nil, 40, { hint = L.SEARCH_HINT, onChange = function(input)
		query = input:GetText() or ""
		list.offset = 0
		regather = true
		ns.DrawSoon()
	end })
	search:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	rankBox = Skin.Dropdown(page, Rank, function() return rankChosen end, function(id)
		rankChosen = id
		list.offset = 0
		regather = true
		ns.DrawSoon()
	end, L.EVERY_RANK, 110, 180)
	classBox = Skin.Dropdown(page, Classes, function() return classChosen end, function(id)
		classChosen = id
		list.offset = 0
		regather = true
		ns.DrawSoon()
	end, L.EVERY_CLASS, 110, 180)
	offlineCheck = Skin.Check(page, L.SHOW_OFFLINE, function()
		local settings = Settings()
		return not settings or settings.showOffline ~= false
	end, function(on)
		W.ChangeEverywhere(function() if Settings() then Settings().showOffline = on and true or false end end)
		list.offset = 0
		regather = true
		ns.DrawSoon()
	end, L.SHOW_OFFLINE_TIP)
	list = Skin.Table(page, {
		width = 520, rows = 12, most = 40, icon = false, nameTitle = L.COL_NAME, nameSort = "name", nameLeast = 150,
		columns = {
			{ key = "level", title = L.COL_LEVEL, width = 34, sort = "level", drop = 3 },
			{ key = "where", title = L.COL_WHERE, width = 150, sort = "where", justify = "LEFT", grow = 1, drop = 1 },
			{ key = "rank", title = L.COL_RANK, width = 92, sort = "rank", drop = 2 },
		},
		onSort = function(sort)
			if sortBy == sort then
				if descending then sortBy, descending = nil, false else descending = true end
			else
				sortBy, descending = sort, false
			end
			list:SetSort(sortBy, sortBy and not descending)
			regather = true
			ns.DrawSoon()
		end,
		onClick = Clicked,
		onDraw = DrawList,
	})
	list:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -12)
	list.empty:SetText(L.MEMBERS_EMPTY)
	list:EachRow(Dress)
	-- (the order waits while the mouse is over the list: a member arriving never moves the row you aim at; the mouse
	-- gone, the list is sorted again)
	local watch = CreateFrame("Frame", nil, list)
	watch:SetScript("OnUpdate", function()
		local over = U.IsMouseOver(list)
		if over == (frozen or false) then return end
		frozen = over or nil
		if not over then ns.DrawSoon() end
	end)
	page.hidden = Skin.Text(page, "GameTooltipTextSmall", "muted")
	page.hidden:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 2, -4)
	BuildCard(page)
	function page:Fit()
		local width, height = self:GetWidth() or 600, self:GetHeight() or 400
		local listWidth = math.floor(width * LIST_SHARE)
		search:SetWidth(math.max(120, listWidth - 250 - 16))
		rankBox:ClearAllPoints()
		rankBox:SetPoint("LEFT", search, "RIGHT", 8, 0)
		classBox:ClearAllPoints()
		classBox:SetPoint("LEFT", rankBox, "RIGHT", 6, 0)
		offlineCheck:ClearAllPoints()
		offlineCheck:SetPoint("TOPLEFT", page, "TOPLEFT", listWidth + GAP, -3)
		list:Resize(listWidth, height - TOOLS - 22)
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", page, "TOPLEFT", listWidth + GAP, -TOOLS)
		card:SetSize(math.max(200, width - listWidth - GAP), height - TOOLS)
	end
end

function ns.DrawMembers()
	if not page then return end
	if not frozen or regather or not entries[1] then
		regather = nil
		local hidden
		entries, hidden = Gather()
		page.hidden:SetText(hidden > 0 and L.OFFLINE_HIDDEN:format(hidden) or "")
	else
		-- (the same order, each member as the last read tells it; one gone from the guild leaves its place)
		local kept = {}
		for _, entry in ipairs(entries) do
			if entry.header then kept[#kept + 1] = entry
			else
				local member = ns.Member(entry.member.full)
				if member then kept[#kept + 1] = { member = member } end
			end
		end
		entries = kept
	end
	if chosen and not ns.Member(chosen) then chosen = nil end
	DrawList()
	DrawCard()
end
