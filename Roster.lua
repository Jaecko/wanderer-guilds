local _, ns = ...

-- The guild as the game tells it: its name, your rank, its message of the day and its information, its ranks, and
-- every member (name, class, level, rank, where they are or how long ago they were last seen, their notes). Read
-- again a moment after the game says the roster changed; asked of the server while the window is open, no more
-- often than the game allows. A read the game could not finish (secret values in a fight, a roster still coming)
-- is marked incomplete: the journal never compares one.
--
-- Each player's characters: one of yours is linked to a main by your own hand (kept for the guild), or by its
-- public note ("alt of Brannok", "reroll Brannok", "Main: Brannok"): a note naming another member with one of
-- those words, or a note that is only that name.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

ns.ASK_EVERY = 20 -- seconds: the roster asked again of the server while the window is open (the game: 10 at most)

local members, byName = {}, {}
local guild = { ranks = {}, can = {} }
ns.Changed = U and U.Signal and U.Signal() or { On = function() end, Fire = function() end }

function ns.Members() return members end
function ns.Guild() return guild end
function ns.Member(name) return name and (byName[name] or byName[U.Fold(name)]) or nil end
function ns.InGuild() return Clean(Safe(IsInGuild)) and true or false end

-- Your own full name as the roster writes it.
function ns.MyFull()
	local me = ns.Member(Clean(Safe(UnitName, "player")))
	return me and me.full or nil
end

-- "Name-Realm": "Name".
function ns.Short(full) return type(full) == "string" and (full:match("^([^%-]+)") or full) or nil end

local function Text(value)
	value = Clean(value)
	return type(value) == "string" and value or ""
end

-- Hours since the member was last seen: 0 while online, nil when the game does not say.
local function Hours(index, online)
	if online then return 0 end
	local years, months, days, hours = Safe(GetGuildRosterLastOnline, index)
	years, months, days, hours = tonumber(Clean(years)), tonumber(Clean(months)), tonumber(Clean(days)), tonumber(Clean(hours))
	if not (years or months or days or hours) then return nil end
	return (((years or 0) * 365 + (months or 0) * 30 + (days or 0)) * 24) + (hours or 0)
end

-- The guild's two texts, from the newest call the game has.
local function Motd()
	local get = C_GuildInfo and C_GuildInfo.GetMOTD or rawget(_G, "GetGuildRosterMOTD")
	return Text(get and Safe(get))
end
local function InfoText()
	local get = C_GuildInfo and C_GuildInfo.GetInfoText or rawget(_G, "GetGuildInfoText")
	return Text(get and Safe(get))
end
function ns.SetMotd(text) guild.motd = Text(text) end -- (the game's GUILD_MOTD event brings it)

-- What your rank allows, asked of the game (each call may be missing: then not allowed).
local function Can(name, ...)
	local fn = rawget(_G, name)
	if C_GuildInfo and C_GuildInfo[name] then fn = C_GuildInfo[name] end
	return fn and Clean(Safe(fn, ...)) and true or false
end

-- Alts -------------------------------------------------------------------------------------------------------------

-- Words of a note saying "another character of": folded, in the ten languages (and what players write).
local ALT_WORDS = { "alt", "alts", "reroll", "rerolle", "reroule", "rr", "twink", "twinkie", "zweitchar", "main", "principal",
	"principale", "personnage", "perso", "pj", "secondario", "secundario", "альт", "твинк", "мейн", "부캐", "본캐", "小号", "小號", "大号", "大號" }
local IS_ALT_WORD = {}
for _, word in ipairs(ALT_WORDS) do IS_ALT_WORD[word] = true end

local function Words(text)
	local out = {}
	for word in U.Fold(text):gmatch("[%a\128-\255]+") do out[#out + 1] = word end
	return out
end

-- The member a note points to as its main, or nil: the note is only that name, or the name stands right by one of the
-- words (at most two words after it: "alt of Kaelis", "Main: Brannok"; or just before it: "Kaelis alt"). A name
-- further from them ("main tank, see Rin") links nothing: a link by hand is there for the rest.
local function MainFromNote(member, folded)
	local note = member.note
	if note == "" then return nil end
	local words = Words(note)
	local function Named(at)
		local word = words[at]
		local other = word and #word >= 3 and folded[word]
		return other and other ~= member and other or nil
	end
	if #words == 1 then return Named(1) end
	for at, word in ipairs(words) do
		if IS_ALT_WORD[word] then
			local found = Named(at + 1) or Named(at + 2) or Named(at - 1)
			if found then return found end
		end
	end
	return nil
end

-- Mains chosen by hand for this guild (Log.lua keeps them): full name -> the main's full name.
local function Links() return ns.GuildData and ns.GuildData().mains or {} end

local function Alts()
	local folded = {}
	for _, member in ipairs(members) do
		member.main, member.alts = nil, nil
		folded[U.Fold(member.name)] = folded[U.Fold(member.name)] or member
	end
	local links = Links()
	-- (mains the players declared themselves, with Wanderer Guild's sharing: their characters of this guild)
	local declared = {}
	for _, card in pairs(ns.Cards and ns.Cards() or {}) do
		if card.main and card.chars then
			for _, full in ipairs(card.chars) do if full ~= card.main then declared[full] = card.main end end
		end
	end
	for _, member in ipairs(members) do
		local chosen = links[member.full]
		local main = chosen and byName[chosen] or nil
		if chosen == false then main = nil
		elseif not main then main = (declared[member.full] and byName[declared[member.full]]) or MainFromNote(member, folded) end
		member.main = main ~= member and main or nil
	end
	-- (a main that is itself another's alt: the one above it, once; never a loop)
	for _, member in ipairs(members) do
		local main = member.main
		if main and main.main and main.main ~= member then member.main = main.main end
		if member.main == member then member.main = nil end
	end
	for _, member in ipairs(members) do
		local main = member.main
		if main then
			main.alts = main.alts or {}
			main.alts[#main.alts + 1] = member
		end
	end
end
ns.Alts = Alts

-- The player behind a character: its main, else itself.
function ns.Player(member) return member and (member.main or member) or nil end

-- Reading -----------------------------------------------------------------------------------------------------------

function ns.Read()
	wipe(members)
	wipe(byName)
	guild.complete = false
	if not ns.InGuild() then
		guild.name, guild.key, guild.total, guild.online = nil, nil, 0, 0
		ns.Changed.Fire()
		return false
	end
	local name, rankName, rankIndex = Safe(GetGuildInfo, "player")
	guild.name, guild.rank, guild.rankIndex = Clean(name), Clean(rankName), tonumber(Clean(rankIndex))
	local realm = Clean(Safe(GetRealmName)) or ""
	guild.key = guild.name and (realm .. "|" .. guild.name) or nil
	local total = tonumber(Clean(Safe(GetNumGuildMembers))) or 0
	local online, read = 0, 0
	for index = 1, total do
		local full, rank, rankAt, level, className, zone, note, officerNote, isOnline, status, class, _, _, mobile, _, _, guid =
			Safe(GetGuildRosterInfo, index)
		full = Clean(full)
		-- (a member whose rank, level or class the game kept secret: shown, but the read is not complete for the journal)
		if type(full) == "string" and full ~= "" and tonumber(Clean(rankAt)) and tonumber(Clean(level)) and Clean(class) then
			read = read + 1
		end
		if type(full) == "string" and full ~= "" then
			local here = Clean(isOnline) and true or false
			local member = {
				index = index, full = full, name = ns.Short(full), guid = Clean(guid),
				rank = Text(rank), rankIndex = tonumber(Clean(rankAt)) or 99, level = tonumber(Clean(level)) or 0,
				className = Text(className), class = Clean(class), zone = Text(zone), note = Text(note), officerNote = Text(officerNote),
				online = here, mobile = Clean(mobile) and true or false, status = tonumber(Clean(status)) or 0,
			}
			member.hours = Hours(index, here)
			if here then online = online + 1 end
			members[#members + 1] = member
			byName[full] = member
			byName[member.name] = byName[member.name] or member
			byName[U.Fold(member.name)] = byName[U.Fold(member.name)] or member
		end
	end
	guild.total, guild.online = total, online
	guild.complete = total > 0 and read == total
	-- Ranks: the game's are numbered from 1, a member's from 0.
	wipe(guild.ranks)
	local count = tonumber(Clean(Safe(GuildControlGetNumRanks))) or 0
	for at = 1, count do guild.ranks[at - 1] = Text(Safe(GuildControlGetRankName, at)) end
	guild.motd = Motd() ~= "" and Motd() or (guild.motd or "")
	guild.info = InfoText()
	local can = guild.can
	can.promote, can.demote, can.invite, can.remove = Can("CanGuildPromote"), Can("CanGuildDemote"), Can("CanGuildInvite"), Can("CanGuildRemove")
	can.motd, can.info = Can("CanEditMOTD"), Can("CanEditGuildInfo")
	can.viewOfficer, can.editOfficer, can.editPublic = Can("CanViewOfficerNote"), Can("CanEditOfficerNote"), Can("CanEditPublicNote")
	can.officer = Can("IsGuildOfficer") or can.promote or can.remove or can.viewOfficer
	Alts()
	ns.Changed.Fire()
	return guild.complete
end

-- The server asked for a fresh roster (its answer: GUILD_ROSTER_UPDATE), never more often than the game allows.
local askedAt = 0
function ns.Ask()
	local now = GetTime and GetTime() or 0
	if now - askedAt < 10 then return end
	askedAt = now
	if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) elseif rawget(_G, "GuildRoster") then pcall(_G.GuildRoster) end
end
function ns.AskAgainSoon() askedAt = 0 end -- (after a change of ours: a rank, an invitation)

-- Where a member is, said: their zone (online), or how long ago they were seen, with its tone
-- ("good" online, nil within a week, "warn" after a week, "bad" after a month).
function ns.Where(member)
	if member.online then
		if member.mobile then return ns.L.ON_MOBILE, "good" end
		return member.zone ~= "" and member.zone or ns.L.ONLINE, "good"
	end
	if not member.hours then return ns.L.SEEN_UNKNOWN, nil end
	local tone = member.hours >= 24 * 30 and "bad" or member.hours >= 24 * 7 and "warn" or nil
	local when = member.hours < 1 and ns.L.SEEN_JUST or U.AgoWords(member.hours * 3600)
	-- (the zone the game kept from their last visit, when it says one)
	if member.zone ~= "" then when = ns.L.SEEN_WHERE:format(when, member.zone) end
	return when, tone
end

-- "Alt of Kaelis" for a character of the guild linked to its main, else nil (for the other addons of the family).
function ns.MainLine(name)
	local member = ns.Member(name)
	local main = member and member.main
	return main and ns.L.ALT_OF:format(main.name) or nil
end

-- How long the player behind a character was last seen: the most recent of its characters (0: one online).
function ns.PlayerHours(member)
	local main = ns.Player(member)
	local best = main.hours
	for _, alt in ipairs(main.alts or {}) do
		if alt.hours and (not best or alt.hours < best) then best = alt.hours end
	end
	return best
end

-- Init --------------------------------------------------------------------------------------------------------------

function ns.InitRoster()
	local readSoon = U.Debounce(0.5, function()
		local complete = ns.Read()
		if ns.Compare then ns.Compare(complete) end
		if complete and ns.SampleHours then ns.SampleHours(ns.Guild().online) end
	end)
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE", "GUILD_RANKS_UPDATE", "GUILD_MOTD" }) do
		pcall(events.RegisterEvent, events, event)
	end
	events:SetScript("OnEvent", function(_, event, text)
		if event == "GUILD_MOTD" then ns.SetMotd(text) end
		readSoon()
	end)
	-- (while the window is open: asked again now and then, the game answering with GUILD_ROSTER_UPDATE)
	local ticker = CreateFrame("Frame")
	local waited = 0
	ticker:SetScript("OnUpdate", function(_, elapsed)
		waited = waited + elapsed
		if waited < ns.ASK_EVERY then return end
		waited = 0
		if ns.WindowShown and ns.WindowShown() then ns.Ask() end
	end)
	ns.Ask()
	readSoon()
end
