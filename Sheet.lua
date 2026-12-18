local _, ns = ...
local L = ns.L

-- A member's character sheet, beside the guild window: the character in 3D (the real one while the game sees them,
-- your target, your group, a nameplate; else rebuilt from the race, sex and gear they share: their face and hair are
-- then their race's own, the game gives no other player's), their gear piece by piece (level, the game's tooltip, a
-- link with Shift), and what they share: talents, roles, attunements and keys, resistances, trades and skills,
-- reputations. Useful to share loot in a raid: who wears what there. Nothing shared: said.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean

local WIDTH, LEFT = 700, 250
local SLOT_ORDER = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
local SLOT_WORDS = { [1] = "HEADSLOT", [2] = "NECKSLOT", [3] = "SHOULDERSLOT", [15] = "BACKSLOT", [5] = "CHESTSLOT", [9] = "WRISTSLOT",
	[10] = "HANDSSLOT", [6] = "WAISTSLOT", [7] = "LEGSSLOT", [8] = "FEETSLOT", [11] = "FINGER0SLOT", [12] = "FINGER1SLOT",
	[13] = "TRINKET0SLOT", [14] = "TRINKET1SLOT", [16] = "MAINHANDSLOT", [17] = "SECONDARYHANDSLOT", [18] = "RANGEDSLOT" }
local SCHOOLS = { "RESISTANCE2_NAME", "RESISTANCE3_NAME", "RESISTANCE4_NAME", "RESISTANCE5_NAME", "RESISTANCE6_NAME" }

local sheet, gearList, infoList
local shown -- the full name of the member shown

function ns.SheetMember() return shown and ns.Member(shown) or nil end

-- The unit the game sees for that member (to show them as they are), or nil.
local function UnitOf(member)
	local units = { "target", "focus", "mouseover" }
	for index = 1, 40 do units[#units + 1] = "raid" .. index end
	for index = 1, 4 do units[#units + 1] = "party" .. index end
	for index = 1, 40 do units[#units + 1] = "nameplate" .. index end
	for _, unit in ipairs(units) do
		if Clean(Safe(UnitIsPlayer, unit)) and Clean(Safe(UnitIsVisible, unit)) then
			local name, realm = Safe(UnitName, unit)
			name, realm = Clean(name), Clean(realm)
			if name and (name == member.name or (realm and (name .. "-" .. realm) == member.full)) then return unit end
		end
	end
	if member.full == ns.MyFull() then return "player" end
	return nil
end

-- Words ------------------------------------------------------------------------------------------------------------------

local function SlotName(slot) return rawget(_G, SLOT_WORDS[slot]) or tostring(slot) end

local function FactionName(id)
	local reputation = rawget(_G, "C_Reputation")
	if reputation and reputation.GetFactionDataByID then
		local data = Safe(reputation.GetFactionDataByID, id)
		if type(data) == "table" and Clean(data.name) then return Clean(data.name) end
	end
	local get = rawget(_G, "GetFactionInfoByID")
	return get and Clean(Safe(get, id)) or nil
end

local STANDING_ROLES = { "bad", "bad", "warn", "muted", "soft", "good", "good", "gold" }
local function Standing(level)
	local words = rawget(_G, "FACTION_STANDING_LABEL" .. level) or tostring(level)
	return Skin.Colorize(words, STANDING_ROLES[level] or "soft")
end

-- The rows of the right column: headings and { name, value } lines.
local function InfoRows(_, card)
	local rows = {}
	local function Head(words) rows[#rows + 1] = { header = words } end
	local function Line(name, value) if value and value ~= "" then rows[#rows + 1] = { name = name, value = value } end end
	if not card then
		Head(L.SHEET_NOTHING)
		return rows
	end
	Head(L.SECTION_SHEET_PLAY)
	Line(L.SHARED_ROLES, ns.RolesText(card.roles))
	Line(L.SHARED_SPEC, ns.SpecText(card.spec))
	Line(L.SHARED_GEAR, card.ilvl and card.ilvl > 0 and L.GEAR_LEVEL:format(card.ilvl) or nil)
	Line(L.SHARED_RAIDS, card.raid and L.WANTS_RAIDS or nil)
	if card.keys or card.att then
		Head(L.SHARED_KEYS)
		for _, key in ipairs(card.att or {}) do Line(L[key == "bwl" and "ATTUNE_BWL" or "ATTUNE_MC"], Skin.Colorize(L.SHEET_ATTUNED, "good")) end
		for _, id in ipairs(card.keys or {}) do
			local name = ns.ItemName(id)
			if name then Line(name, Skin.Colorize(L.SHEET_CARRIED, "good")) end
		end
	end
	if card.resist then
		Head(L.SHEET_RESIST)
		local values = {}
		for value in card.resist:gmatch("%d+") do values[#values + 1] = tonumber(value) end
		for index, word in ipairs(SCHOOLS) do Line(rawget(_G, word) or L["RESIST_" .. index], tostring(values[index] or 0)) end
	end
	if card.skills then
		Head(L.SHEET_SKILLS)
		for name, rank, most in card.skills:gmatch("([^:;]+):(%d+):(%d+)") do Line(name, rank .. " / " .. most) end
	end
	if card.reps then
		Head(L.SHEET_REPS)
		local reps = {}
		for id, level in card.reps:gmatch("(%d+):(%d+)") do
			local name = FactionName(tonumber(id))
			if name then reps[#reps + 1] = { name = name, level = tonumber(level) } end
		end
		table.sort(reps, function(a, b) if a.level ~= b.level then return a.level > b.level end return a.name < b.name end)
		for _, rep in ipairs(reps) do Line(rep.name, Standing(rep.level)) end
	end
	return rows
end

-- Drawing ------------------------------------------------------------------------------------------------------------------

local gearRows, infoRows = {}, {}

local function DrawGear()
	local offset = gearList:Clamp(#gearRows)
	for index, row in ipairs(gearList.rows) do
		local item = gearRows[offset + index]
		if item then
			local id = tonumber(item.item:match("^(%d+)"))
			local link = "item:" .. item.item
			local level = U.ItemLevel and U.ItemLevel(link)
			row:Fill({ name = ns.ItemName(id) or SlotName(item.slot), icon = U.ItemIcon(id), quality = U.ItemQuality(id), link = link }, false,
				{ level = Skin.Colorize(level and tostring(level) or "", "soft") })
		else
			row:Fill(nil)
		end
	end
	gearList.empty:SetShown(gearRows[1] == nil)
end

local function DrawInfo()
	local offset = infoList:Clamp(#infoRows)
	for index, row in ipairs(infoList.rows) do
		local item = infoRows[offset + index]
		if item and item.header then row:Fill({ header = item.header })
		elseif item then row:Fill({ name = item.name, color = Skin.COLORS.label }, false, { value = item.value })
		else row:Fill(nil) end
	end
end

local function Draw()
	if not (sheet and sheet:IsShown()) then return end
	local member = ns.SheetMember()
	if not member then return sheet:Hide() end
	local card = ns.Card(member.full)
	if member.full == ns.MyFull() and ns.Sharing() then card = ns.MyCard() end
	sheet.title:SetText(member.name)
	local r, g, b = U.ClassColor(member.class)
	if r then sheet.title:SetTextColor(r, g, b) end
	sheet.sub:SetText(L.LEVEL_CLASS:format(member.level, member.className) .. "   " .. Skin.Colorize(member.rank, "label"))
	-- The character: the real one, else rebuilt, else nothing to show.
	local unit = UnitOf(member)
	local items = {}
	wipe(gearRows)
	for _, slot in ipairs(SLOT_ORDER) do
		local item = card and card.gear and card.gear[slot]
		if item then
			gearRows[#gearRows + 1] = { slot = slot, item = item }
			items[#items + 1] = "item:" .. item
		end
	end
	local model = sheet.model
	if unit then
		model:ShowUnit(unit)
		model:Show()
		sheet.how:SetText(Skin.Colorize(L.MODEL_LIVE, "good"))
	elseif card and card.race and model:ShowDressed(card.race, card.sex, items) then
		model:Show()
		sheet.how:SetText(Skin.Colorize(L.MODEL_REBUILT, "muted"))
	else
		model:Clear()
		model:Hide()
		sheet.how:SetText(Skin.Colorize(L.MODEL_NONE, "muted"))
	end
	gearList.empty:SetText(card and L.SHEET_NO_GEAR or L.SHEET_NOTHING)
	DrawGear()
	infoRows = InfoRows(member, card)
	DrawInfo()
end
ns.DrawSheet = Draw

local function Create()
	sheet = Skin.Window({ name = "WandererGuildSheet", kind = "sheet", kicker = L.SHEET_KICKER, title = "", sounds = false, gap = 8,
		key = "guildSheet", width = WIDTH, height = 600, minWidth = 640, maxWidth = 960, pad = {},
		onClose = function(self) shown = nil self:Hide() end,
		Build = function(self)
			sheet = self
			local margin = self.margin
			self.sub = Skin.Text(self, "GameTooltipTextSmall", "soft")
			self.sub:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -(self.bodyTop or 60) + 4)
			self.model = Skin.Model3D(self, { dress = true, tip = L.MODEL_TIP, tipPad = L.MODEL_TIP })
			self.how = Skin.Text(self, "GameTooltipTextSmall", "muted")
			self.how:SetJustifyH("LEFT")
			gearList = Skin.Table(self, {
				width = LEFT, rows = 8, most = 20, rowHeight = Skin.ROW.compact, titles = false,
				columns = { { key = "level", title = "", width = 30 } },
				onClick = function(entry) if entry.link then U.ItemClick(entry.link) end end,
				onDraw = DrawGear,
			})
			infoList = Skin.Table(self, {
				width = WIDTH - LEFT - 40, rows = 12, most = 40, rowHeight = Skin.ROW.compact, icon = false, titles = false,
				nameLeast = 130, nameMost = 150, columns = { { key = "value", title = "", width = 120, grow = 1 } },
				onClick = function() end,
				onDraw = DrawInfo,
			})
		end,
		Layout = function(self, width, height)
			local margin = self.margin
			local top = (self.bodyTop or 60) + 16
			local modelHeight = math.floor((height - top - margin) * 0.45)
			self.model:ClearAllPoints()
			self.model:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -top)
			self.model:SetSize(LEFT, modelHeight)
			self.how:ClearAllPoints()
			self.how:SetPoint("TOPLEFT", self.model, "BOTTOMLEFT", 0, -4)
			self.how:SetWidth(LEFT)
			gearList:ClearAllPoints()
			gearList:SetPoint("TOPLEFT", self.how, "BOTTOMLEFT", 0, -6)
			gearList:Resize(LEFT, height - top - modelHeight - 30 - margin)
			infoList:ClearAllPoints()
			infoList:SetPoint("TOPLEFT", self, "TOPLEFT", margin + LEFT + 16, -top)
			infoList:Resize(width - LEFT - 16 - margin * 2, height - top - margin)
			Draw()
		end,
	})
	if Skin.ShareModel then Skin.ShareModel(sheet.model, sheet) end
end

-- Open for a member beside the guild window (the same again: closed).
function ns.OpenSheet(full)
	if not full then return end
	if not sheet then Create() end
	if sheet:IsShown() and shown == full then
		shown = nil
		return sheet:Hide()
	end
	shown = full
	sheet:Open(ns.Window())
	Draw()
end
function ns.Sheet() return sheet end -- (tests)
