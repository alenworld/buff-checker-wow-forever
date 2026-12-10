local addonName, ns = ...

ns.UI = ns.UI or {}

local ROW_HEIGHT = 22
local MAX_VISIBLE_ROWS = 14
local deferredShow = false

local mainFrame
local tabButtons = {}
local contentFrames = {}
local buffRows = {}
local consumableRows = {}
local playerRows = {}
local statusLabel
local scrollChildBuffs
local scrollChildCons
local scrollChildPlayers

local STATUS_COLOR = {
	ready = { 0.2, 0.85, 0.35 },
	notready = { 0.95, 0.35, 0.3 },
	incomplete = { 0.95, 0.75, 0.2 },
}

local function StatusText(status)
	if status == "ready" then
		return "Ready"
	elseif status == "incomplete" then
		return "Incomplete"
	end
	return "Not ready"
end

local function SafeSetPoint(frame, ...)
	if InCombatLockdown and InCombatLockdown() then
		-- Перемещение/ресайз protected UI в бою откладываем.
		return false
	end
	frame:ClearAllPoints()
	frame:SetPoint(...)
	return true
end

local function CreateBackdrop(frame)
	-- BackdropTemplate — modern API (Forever 12.0-based).
	if frame.SetBackdrop then
		frame:SetBackdrop({
			bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
			tile = true,
			tileSize = 32,
			edgeSize = 16,
			insets = { left = 4, right = 4, top = 4, bottom = 4 },
		})
		frame:SetBackdropColor(0.08, 0.08, 0.1, 0.95)
	end
end

local function CreateTabButton(parent, id, label, x)
	local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	btn:SetSize(110, 24)
	btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -28)
	btn:SetText(label)
	btn:SetScript("OnClick", function()
		ns.UI.ShowTab(id)
	end)
	tabButtons[id] = btn
	return btn
end

local function HighlightTab(active)
	for id, btn in pairs(tabButtons) do
		if id == active then
			btn:Disable()
		else
			btn:Enable()
		end
	end
end

local function EnsureRow(pool, parent, index)
	local row = pool[index]
	if row then
		row:Show()
		return row
	end
	row = CreateFrame("Button", nil, parent)
	row:SetHeight(ROW_HEIGHT)
	row:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, -((index - 1) * ROW_HEIGHT + 4))
	row:SetPoint("RIGHT", parent, "RIGHT", -4, 0)

	row.bg = row:CreateTexture(nil, "BACKGROUND")
	row.bg:SetAllPoints()
	if index % 2 == 0 then
		row.bg:SetColorTexture(1, 1, 1, 0.04)
	else
		row.bg:SetColorTexture(0, 0, 0, 0)
	end

	row.left = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.left:SetPoint("LEFT", 6, 0)
	row.left:SetJustifyH("LEFT")

	row.right = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	row.right:SetPoint("RIGHT", -6, 0)
	row.right:SetJustifyH("RIGHT")

	row:SetScript("OnEnter", function(self)
		if self.tooltip then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.tooltipTitle or "RaidBuffChecker", 1, 1, 1)
			GameTooltip:AddLine(self.tooltip, 0.9, 0.9, 0.9, true)
			GameTooltip:Show()
		end
		self.bg:SetColorTexture(0.3, 0.5, 0.8, 0.25)
	end)
	row:SetScript("OnLeave", function(self)
		GameTooltip:Hide()
		if index % 2 == 0 then
			self.bg:SetColorTexture(1, 1, 1, 0.04)
		else
			self.bg:SetColorTexture(0, 0, 0, 0)
		end
	end)

	pool[index] = row
	return row
end

local function HideExtra(pool, fromIndex)
	for i = fromIndex, #pool do
		pool[i]:Hide()
	end
end

local function RefreshPlayerTable(scan)
	local members = scan and scan.members or {}
	for i, m in ipairs(members) do
		local row = EnsureRow(playerRows, scrollChildPlayers, i)
		local ev = m.buffEval or { status = "incomplete", missing = {} }
		local status = ev.status
		local c = STATUS_COLOR[status] or STATUS_COLOR.incomplete
		row.left:SetText(m.name or "?")
		row.right:SetText(StatusText(status))
		row.right:SetTextColor(c[1], c[2], c[3])
		local tipParts = {}
		if status == "incomplete" then
			tipParts[#tipParts + 1] = "Aura data unavailable for this player."
		elseif #ev.missing > 0 then
			tipParts[#tipParts + 1] = "Missing:"
			for _, miss in ipairs(ev.missing) do
				tipParts[#tipParts + 1] = "• " .. miss.label
			end
		else
			tipParts[#tipParts + 1] = "All relevant class buffs present."
		end
		row.tooltipTitle = m.name
		row.tooltip = table.concat(tipParts, "\n")
		row:SetScript("OnClick", nil)
	end
	HideExtra(playerRows, #members + 1)
	scrollChildPlayers:SetHeight(math.max(40, #members * ROW_HEIGHT + 8))
end

local function RefreshBuffMissingList(scan)
	local list = scan and scan.missingByBuff or {}
	local shown = 0
	for _, entry in ipairs(list) do
		local missCount = #(entry.missingNames or {})
		local incCount = #(entry.incompleteNames or {})
		if missCount > 0 or incCount > 0 then
			shown = shown + 1
			local row = EnsureRow(buffRows, scrollChildBuffs, shown)
			local right
			if missCount > 0 then
				right = string.format("missing %d", missCount)
			else
				right = string.format("incomplete %d", incCount)
			end
			row.left:SetText(entry.label)
			row.right:SetText(right)
			row.right:SetTextColor(0.95, 0.55, 0.3)
			local tip = ""
			if missCount > 0 then
				tip = tip .. "Missing: " .. table.concat(entry.missingNames, ", ")
			end
			if incCount > 0 then
				if tip ~= "" then tip = tip .. "\n" end
				tip = tip .. "Incomplete: " .. table.concat(entry.incompleteNames, ", ")
			end
			tip = tip .. "\n\nClick to announce missing players to raid/party chat."
			row.tooltipTitle = entry.label
			row.tooltip = tip
			local buffId = entry.id
			row:SetScript("OnClick", function()
				ns.AnnounceMissingBuff(buffId)
			end)
		end
	end
	if shown == 0 then
		shown = 1
		local row = EnsureRow(buffRows, scrollChildBuffs, 1)
		if scan and scan.isIncomplete then
			row.left:SetText("Scan incomplete — cannot claim full ready")
			row.right:SetText("Incomplete")
			row.right:SetTextColor(0.95, 0.75, 0.2)
			row.tooltip = "Some members could not be scanned."
		else
			row.left:SetText("All relevant class buffs OK")
			row.right:SetText("Ready")
			row.right:SetTextColor(0.2, 0.85, 0.35)
			row.tooltip = "No missing class buffs for current group."
		end
		row:SetScript("OnClick", nil)
	end
	HideExtra(buffRows, shown + 1)
	scrollChildBuffs:SetHeight(math.max(40, shown * ROW_HEIGHT + 8))
end

local function RefreshConsumables(scan)
	local list = scan and scan.missingByConsumable or {}
	local shown = 0
	for _, entry in ipairs(list) do
		local missCount = #(entry.missingNames or {})
		local incCount = #(entry.incompleteNames or {})
		shown = shown + 1
		local row = EnsureRow(consumableRows, scrollChildCons, shown)
		local right
		if missCount == 0 and incCount == 0 then
			right = "OK"
			row.right:SetTextColor(0.2, 0.85, 0.35)
		elseif missCount > 0 then
			right = string.format("missing %d", missCount)
			row.right:SetTextColor(0.95, 0.55, 0.3)
		else
			right = string.format("incomplete %d", incCount)
			row.right:SetTextColor(0.95, 0.75, 0.2)
		end
		row.left:SetText(entry.label)
		row.right:SetText(right)
		local tipParts = {}
		if missCount > 0 then
			tipParts[#tipParts + 1] = "Missing: " .. table.concat(entry.missingNames, ", ")
		end
		if incCount > 0 then
			tipParts[#tipParts + 1] = "Incomplete: " .. table.concat(entry.incompleteNames, ", ")
		end
		if #tipParts == 0 then
			tipParts[1] = "Everyone checked has this consumable."
		end
		row.tooltipTitle = entry.label
		row.tooltip = table.concat(tipParts, "\n")
		row:SetScript("OnClick", nil)
	end
	if shown == 0 then
		shown = 1
		local row = EnsureRow(consumableRows, scrollChildCons, 1)
		row.left:SetText("No consumable checks enabled")
		row.right:SetText("-")
		row.right:SetTextColor(0.7, 0.7, 0.7)
		row.tooltip = "Enable checks in Settings."
		row:SetScript("OnClick", nil)
	end
	HideExtra(consumableRows, shown + 1)
	scrollChildCons:SetHeight(math.max(40, shown * ROW_HEIGHT + 8))
end

local function MakeCheckbox(parent, label, x, y, getValue, setValue)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	cb:SetChecked(getValue())
	local text = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
	text:SetText(label)
	cb:SetScript("OnClick", function(self)
		setValue(self:GetChecked())
		ns.RequestScan(true)
	end)
	return cb
end

local function BuildSettings(parent)
	local y = -8
	local title = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 12, y)
	title:SetText("Situational class buffs")
	y = y - 28

	local sitKeys = {
		{ key = "divineSpirit", label = "Divine Spirit" },
		{ key = "shadowProtection", label = "Shadow Protection" },
		{ key = "trueshotAura", label = "Trueshot Aura" },
		{ key = "bloodPact", label = "Blood Pact" },
		{ key = "thorns", label = "Thorns" },
		{ key = "dampenMagic", label = "Dampen Magic" },
		{ key = "amplifyMagic", label = "Amplify Magic" },
	}
	for _, item in ipairs(sitKeys) do
		MakeCheckbox(parent, item.label, 12, y, function()
			return ns.db.situational[item.key]
		end, function(v)
			ns.db.situational[item.key] = v and true or false
		end)
		y = y - 26
	end

	y = y - 10
	local title2 = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title2:SetPoint("TOPLEFT", 12, y)
	title2:SetText("Consumable checks")
	y = y - 28

	local consKeys = {
		{ key = "requireFlaskOrElixir", label = "Flask / Elixir" },
		{ key = "requireFood", label = "Food buff" },
		{ key = "requireWeaponEnhancement", label = "Weapon oil / stone (tank & melee)" },
	}
	for _, item in ipairs(consKeys) do
		MakeCheckbox(parent, item.label, 12, y, function()
			return ns.db.consumables[item.key] ~= false
		end, function(v)
			ns.db.consumables[item.key] = v and true or false
		end)
		y = y - 26
	end

	y = y - 8
	local note = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	note:SetPoint("TOPLEFT", 12, y)
	note:SetPoint("RIGHT", -12, 0)
	note:SetJustifyH("LEFT")
	note:SetText("Paladin blessings are always treated as one family when a Paladin is present. No sounds are played.")
end

local function CreateScrollArea(parent, name)
	local scroll = CreateFrame("ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, -8)
	scroll:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -28, 8)
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(1, 1)
	scroll:SetScrollChild(child)
	return scroll, child
end

function ns.UI.Init()
	if mainFrame then
		return
	end

	mainFrame = CreateFrame("Frame", "RaidBuffCheckerFrame", UIParent, "BackdropTemplate")
	mainFrame:SetSize(ns.db.window.width or 520, ns.db.window.height or 420)
	mainFrame:SetFrameStrata("DIALOG")
	mainFrame:SetMovable(true)
	mainFrame:EnableMouse(true)
	mainFrame:RegisterForDrag("LeftButton")
	mainFrame:SetScript("OnDragStart", function(self)
		if not InCombatLockdown or not InCombatLockdown() then
			self:StartMoving()
		end
	end)
	mainFrame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, _, x, y = self:GetPoint(1)
		ns.db.window.point = point
		ns.db.window.x = x
		ns.db.window.y = y
	end)
	mainFrame:Hide()
	CreateBackdrop(mainFrame)

	local point = ns.db.window.point or "CENTER"
	local x = ns.db.window.x or 0
	local y = ns.db.window.y or 0
	mainFrame:SetPoint(point, UIParent, point, x, y)

	-- Escape закрывает окно.
	tinsert(UISpecialFrames, "RaidBuffCheckerFrame")

	local title = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOP", 0, -8)
	title:SetText("RaidBuffChecker")

	local close = CreateFrame("Button", nil, mainFrame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -2, -2)

	CreateTabButton(mainFrame, "buffs", "Class Buffs", 16)
	CreateTabButton(mainFrame, "consumables", "Consumables", 132)
	CreateTabButton(mainFrame, "settings", "Settings", 248)

	local scanBtn = CreateFrame("Button", nil, mainFrame, "UIPanelButtonTemplate")
	scanBtn:SetSize(70, 24)
	scanBtn:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -36, -28)
	scanBtn:SetText("Scan")
	scanBtn:SetScript("OnClick", function()
		ns.RequestScan(true)
	end)

	statusLabel = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	statusLabel:SetPoint("TOPLEFT", 16, -56)
	statusLabel:SetPoint("RIGHT", -16, 0)
	statusLabel:SetJustifyH("LEFT")
	statusLabel:SetText("Ready.")

	-- Content panels
	local contentY = -74
	for _, id in ipairs({ "buffs", "consumables", "settings" }) do
		local f = CreateFrame("Frame", nil, mainFrame, "BackdropTemplate")
		f:SetPoint("TOPLEFT", 12, contentY)
		f:SetPoint("BOTTOMRIGHT", -12, 12)
		CreateBackdrop(f)
		f:Hide()
		contentFrames[id] = f
	end

	-- Class buffs: слева игроки (Ready/Not ready), справа missing (клик → чат).
	local buffs = contentFrames.buffs
	local playersHeader = buffs:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	playersHeader:SetPoint("TOPLEFT", 12, -8)
	playersHeader:SetText("Players (class buffs only)")

	local missHeader = buffs:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	missHeader:SetPoint("TOPLEFT", buffs, "TOP", 8, -8)
	missHeader:SetText("Missing buffs (click to announce)")

	local playersScroll, playersChild = CreateScrollArea(buffs, "RaidBuffCheckerPlayersScroll")
	playersScroll:ClearAllPoints()
	playersScroll:SetPoint("TOPLEFT", 8, -28)
	playersScroll:SetPoint("BOTTOMLEFT", 8, 8)
	playersScroll:SetPoint("RIGHT", buffs, "CENTER", -16, 0)
	scrollChildPlayers = playersChild

	local buffScroll, buffChild = CreateScrollArea(buffs, "RaidBuffCheckerBuffScroll")
	buffScroll:ClearAllPoints()
	buffScroll:SetPoint("TOPLEFT", buffs, "TOP", 4, -28)
	buffScroll:SetPoint("BOTTOMRIGHT", -28, 8)
	scrollChildBuffs = buffChild

	-- Consumables panel
	local consHeader = contentFrames.consumables:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	consHeader:SetPoint("TOPLEFT", 12, -8)
	consHeader:SetText("Missing consumables by type (class/role aware)")

	local consScroll, consChild = CreateScrollArea(contentFrames.consumables, "RaidBuffCheckerConsScroll")
	consScroll:ClearAllPoints()
	consScroll:SetPoint("TOPLEFT", 8, -28)
	consScroll:SetPoint("BOTTOMRIGHT", -28, 8)
	scrollChildCons = consChild

	BuildSettings(contentFrames.settings)

	ns.UI.ShowTab(ns.db.activeTab or "buffs")
end

function ns.UI.ShowTab(id)
	if not contentFrames[id] then
		id = "buffs"
	end
	ns.db.activeTab = id
	for tabId, frame in pairs(contentFrames) do
		if tabId == id then
			frame:Show()
		else
			frame:Hide()
		end
	end
	HighlightTab(id)
	ns.UI.Refresh()
end

function ns.UI.Refresh()
	if not mainFrame then
		return
	end
	local scan = ns.GetLastScan and ns.GetLastScan() or nil
	if statusLabel then
		if not scan then
			statusLabel:SetText("No scan yet.")
		elseif scan.isIncomplete then
			statusLabel:SetText(string.format(
				"Incomplete scan: %d member(s) unreadable — not claiming full ready. Group: %s.",
				scan.incompleteCount or 0,
				scan.groupType or "?"
			))
			statusLabel:SetTextColor(0.95, 0.75, 0.2)
		else
			statusLabel:SetText(string.format(
				"Scan OK · %d players · %d relevant class buff checks · group: %s",
				#(scan.members or {}),
				#(scan.activeDefs or {}),
				scan.groupType or "?"
			))
			statusLabel:SetTextColor(0.8, 0.9, 0.8)
		end
	end

	local tab = ns.db and ns.db.activeTab or "buffs"
	if tab == "buffs" then
		RefreshPlayerTable(scan)
		RefreshBuffMissingList(scan)
	elseif tab == "consumables" then
		RefreshConsumables(scan)
	end
end

function ns.UI.Show()
	if not mainFrame then
		ns.UI.Init()
	end
	if InCombatLockdown and InCombatLockdown() then
		-- Показ обычного (не secure) фрейма обычно безопасен; всё же отметим.
		deferredShow = false
	end
	mainFrame:Show()
	ns.RequestScan(true)
	ns.UI.Refresh()
end

function ns.UI.Hide()
	if mainFrame then
		mainFrame:Hide()
	end
end

function ns.UI.Toggle()
	if not mainFrame then
		ns.UI.Init()
	end
	if mainFrame:IsShown() then
		ns.UI.Hide()
	else
		ns.UI.Show()
	end
end

function ns.UI.FlushDeferred()
	if deferredShow and mainFrame then
		mainFrame:Show()
		deferredShow = false
	end
end
