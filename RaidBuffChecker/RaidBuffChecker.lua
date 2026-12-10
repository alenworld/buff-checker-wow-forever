local addonName, ns = ...

ns.version = "1.0.0"

local eventFrame = CreateFrame("Frame")
ns.eventFrame = eventFrame

local SCAN_THROTTLE = 0.75
local pendingScan = false
local scanElapsed = 0
local lastScanResult = nil

local function Debug(...)
	if ns.db and ns.db.debug then
		print("|cff66ccffRaidBuffChecker:|r", ...)
	end
end

--- Forever 1.60.1: секретные значения (Midnight-style) могут блокировать чтение аур.
local function IsReadable(v)
	if v == nil then
		return false
	end
	-- Неизвестно, всегда ли issecretvalue есть на 1.60.1 — проверяем наличие.
	if issecretvalue and issecretvalue(v) then
		return false
	end
	if canaccessvalue and not canaccessvalue(v) then
		return false
	end
	return true
end

--- Сбор аур юнита. Предпочитаем C_UnitAuras; иначе UnitAura.
-- Неопределённость API Forever 1.60.1: точный набор полей AuraData и фильтров
-- может отличаться от Midnight — при сбое помечаем incomplete.
function ns.ScanUnitAuras(unit)
	local byName = {}
	local bySpellId = {}
	local readableCount = 0
	local sawSecretOrBlocked = false

	local function ingest(name, spellId)
		if name and IsReadable(name) then
			byName[string.lower(name)] = true
			readableCount = readableCount + 1
		elseif name and not IsReadable(name) then
			sawSecretOrBlocked = true
		end
		if spellId and IsReadable(spellId) and type(spellId) == "number" then
			bySpellId[spellId] = true
		elseif spellId and not IsReadable(spellId) then
			sawSecretOrBlocked = true
		end
	end

	-- Современный путь (12.0-based / Forever).
	if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		local index = 1
		-- HELPLESS: фильтр "HELPFUL" — стандартный для баффов на modern API.
		while true do
			local ok, auraData = pcall(C_UnitAuras.GetAuraDataByIndex, unit, index, "HELPFUL")
			if not ok then
				-- API вызвал ошибку (возможен combat restriction) — incomplete.
				return nil, "error"
			end
			if not auraData then
				break
			end
			local name = auraData.name
			local spellId = auraData.spellId
			ingest(name, spellId)
			index = index + 1
			if index > 80 then
				break
			end
		end
	else
		-- Fallback: UnitAura (классический итератор).
		-- На Forever предпочтителен C_UnitAuras; этот путь — страховка.
		local index = 1
		while true do
			local name, _, _, _, _, _, _, _, _, spellId = UnitAura(unit, index, "HELPFUL")
			if not name then
				break
			end
			ingest(name, spellId)
			index = index + 1
			if index > 80 then
				break
			end
		end
	end

	-- Если юнит существует, но мы ничего не смогли прочитать и видели блокировки —
	-- либо аур реально нет (ok), либо incomplete. Пустой список без блокеров = ok.
	if sawSecretOrBlocked and readableCount == 0 then
		return nil, "secret"
	end

	return { byName = byName, bySpellId = bySpellId }, "ok"
end

local function GetGroupType()
	if IsInRaid() then
		return "raid"
	elseif IsInGroup() then
		return "party"
	end
	return "solo"
end

function ns.GetChatChannel()
	if IsInRaid() then
		return "RAID"
	elseif IsInGroup() then
		return "PARTY"
	end
	return nil
end

--- Список участников для скана (включая игрока).
function ns.GetGroupMembers()
	local members = {}
	local groupType = GetGroupType()

	local function push(unit)
		if not UnitExists(unit) then
			return
		end
		local name = UnitName(unit)
		if not name or name == "" or name == "Unknown" then
			-- Имя ещё не доступно — incomplete для этого слота.
			name = unit
		end
		local _, classFile = UnitClass(unit)
		local roleAssigned = "NONE"
		if UnitGroupRolesAssigned then
			local ok, role = pcall(UnitGroupRolesAssigned, unit)
			if ok and role then
				roleAssigned = role
			end
		end
		members[#members + 1] = {
			unit = unit,
			name = name,
			classFile = classFile,
			roleAssigned = roleAssigned,
		}
	end

	if groupType == "raid" then
		local n = GetNumGroupMembers() or 0
		for i = 1, n do
			push("raid" .. i)
		end
	elseif groupType == "party" then
		push("player")
		local n = GetNumSubgroupMembers() or 0
		for i = 1, n do
			push("party" .. i)
		end
	else
		push("player")
	end

	return members, groupType
end

--- Полный скан группы.
function ns.RunScan()
	local members, groupType = ns.GetGroupMembers()
	local presentClasses = ns.Buffs.CollectPresentClasses(members)
	local activeDefs = ns.Buffs.GetActiveDefs(presentClasses)

	local incompleteCount = 0
	for _, m in ipairs(members) do
		-- Юнит вне дистанции/фазы: UnitIsVisible часто false → ауры недоступны.
		local canCheck = UnitExists(m.unit)
		if canCheck and UnitIsConnected and not UnitIsConnected(m.unit) then
			m.scanState = "incomplete"
			m.auras = nil
			incompleteCount = incompleteCount + 1
		elseif canCheck then
			-- UnitIsVisible: на Forever/phasing может врать; используем как мягкий сигнал.
			local auras, state = ns.ScanUnitAuras(m.unit)
			if state ~= "ok" or not auras then
				m.scanState = "incomplete"
				m.auras = nil
				incompleteCount = incompleteCount + 1
			else
				m.scanState = "ok"
				m.auras = auras
			end
		else
			m.scanState = "incomplete"
			m.auras = nil
			incompleteCount = incompleteCount + 1
		end

		m.buffEval = ns.Buffs.EvaluateMember(m, activeDefs)
		m.consumableEval = ns.Consumables.EvaluateMember(m)
	end

	local result = {
		timestamp = GetTime and GetTime() or 0,
		groupType = groupType,
		members = members,
		presentClasses = presentClasses,
		activeDefs = activeDefs,
		missingByBuff = ns.Buffs.BuildMissingByBuff(members, activeDefs),
		missingByConsumable = ns.Consumables.BuildMissingByType(members),
		incompleteCount = incompleteCount,
		isIncomplete = incompleteCount > 0,
	}
	lastScanResult = result
	ns.lastScan = result
	Debug("scan done members=", #members, "incomplete=", incompleteCount, "buffDefs=", #activeDefs)
	if ns.UI and ns.UI.Refresh then
		ns.UI.Refresh()
	end
	return result
end

function ns.GetLastScan()
	return lastScanResult
end

function ns.RequestScan(immediate)
	if immediate then
		pendingScan = false
		scanElapsed = 0
		ns.RunScan()
		return
	end
	pendingScan = true
	scanElapsed = 0
end

--- Клик по отсутствующему классовому баффу → сообщение в RAID/PARTY.
function ns.AnnounceMissingBuff(buffId)
	local scan = lastScanResult
	if not scan then
		ns.RunScan()
		scan = lastScanResult
	end
	if not scan then
		return
	end

	local channel = ns.GetChatChannel()
	if not channel then
		print("|cff66ccffRaidBuffChecker:|r Not in a party or raid.")
		return
	end

	local row
	for _, r in ipairs(scan.missingByBuff or {}) do
		if r.id == buffId then
			row = r
			break
		end
	end
	if not row then
		return
	end

	local names = row.missingNames or {}
	if #names == 0 then
		print("|cff66ccffRaidBuffChecker:|r No players missing " .. (row.label or buffId) .. ".")
		return
	end

	-- SendChatMessage из клика = hardware event (нужно для SAY; RAID/PARTY обычно ок).
	local msg = string.format("%s missing: %s", row.label or buffId, table.concat(names, ", "))
	-- Ограничение длины чата ~255.
	if #msg > 250 then
		msg = string.sub(msg, 1, 247) .. "..."
	end
	SendChatMessage(msg, channel)
end

-- ========== Events ==========

local events = {}

function events.ADDON_LOADED(_, name)
	if name ~= addonName then
		return
	end
	ns.Config.EnsureDB()
	if ns.UI and ns.UI.Init then
		ns.UI.Init()
	end
	ns.RequestScan(true)
end

function events.PLAYER_ENTERING_WORLD()
	ns.RequestScan(false)
end

function events.GROUP_ROSTER_UPDATE()
	ns.RequestScan(false)
end

function events.PARTY_MEMBER_ENABLE()
	ns.RequestScan(false)
end

function events.PARTY_MEMBER_DISABLE()
	ns.RequestScan(false)
end

function events.UNIT_AURA(_, unit)
	if not unit then
		return
	end
	-- Реагируем только на участников своей группы.
	if unit == "player" or string.match(unit, "^party%d") or string.match(unit, "^raid%d") then
		ns.RequestScan(false)
	end
end

function events.PLAYER_REGEN_ENABLED()
	-- После боя можно безопасно обновить UI, если отложили.
	if ns.UI and ns.UI.FlushDeferred then
		ns.UI.FlushDeferred()
	end
	ns.RequestScan(false)
end

function events.ROLE_CHANGED_INFORM()
	ns.RequestScan(false)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
	local handler = events[event]
	if handler then
		handler(event, ...)
	end
end)

eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
eventFrame:RegisterEvent("PARTY_MEMBER_ENABLE")
eventFrame:RegisterEvent("PARTY_MEMBER_DISABLE")
eventFrame:RegisterEvent("UNIT_AURA")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
-- ROLE_CHANGED_INFORM может отсутствовать на части сборок — pcall регистрации.
pcall(function()
	eventFrame:RegisterEvent("ROLE_CHANGED_INFORM")
end)

-- Throttled OnUpdate для отложенных сканов (не каждый кадр).
eventFrame:SetScript("OnUpdate", function(_, elapsed)
	if not pendingScan then
		return
	end
	scanElapsed = scanElapsed + elapsed
	if scanElapsed >= SCAN_THROTTLE then
		pendingScan = false
		scanElapsed = 0
		ns.RunScan()
	end
end)

-- ========== Slash commands ==========

SLASH_RAIDBUFFCHECKER1 = "/rbc"
SLASH_RAIDBUFFCHECKER2 = "/raidbuffchecker"

SlashCmdList.RAIDBUFFCHECKER = function(msg)
	msg = msg or ""
	msg = string.gsub(msg, "^%s+", "")
	msg = string.gsub(msg, "%s+$", "")
	msg = string.lower(msg)
	if msg == "" or msg == "toggle" then
		if ns.UI then
			ns.UI.Toggle()
		end
	elseif msg == "scan" then
		ns.RequestScan(true)
		print("|cff66ccffRaidBuffChecker:|r Scan complete.")
	elseif msg == "buffs" or msg == "class" then
		if ns.UI then
			ns.UI.ShowTab("buffs")
			ns.UI.Show()
		end
	elseif msg == "consumables" or msg == "cons" then
		if ns.UI then
			ns.UI.ShowTab("consumables")
			ns.UI.Show()
		end
	elseif msg == "settings" or msg == "config" then
		if ns.UI then
			ns.UI.ShowTab("settings")
			ns.UI.Show()
		end
	elseif msg == "debug" then
		ns.db.debug = not ns.db.debug
		print("|cff66ccffRaidBuffChecker:|r debug =", tostring(ns.db.debug))
	elseif msg == "help" then
		print("|cff66ccffRaidBuffChecker|r commands:")
		print("  /rbc — toggle main window")
		print("  /rbc scan — rescan group")
		print("  /rbc buffs — class buffs panel")
		print("  /rbc consumables — consumables panel")
		print("  /rbc settings — settings")
		print("  /rbc debug — toggle debug prints")
		print("  /rbc help — this list")
	else
		print("|cff66ccffRaidBuffChecker:|r Unknown command. Try /rbc help")
	end
end
