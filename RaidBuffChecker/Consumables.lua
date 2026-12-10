local addonName, ns = ...

ns.Consumables = ns.Consumables or {}

--[[
  Расходники: фласка/эликсиры, еда, заточка/масло оружия.
  Ожидания зависят от роли (tank / healer / melee / ranged).
  Сопоставление — по имени ауры и известным spell ID; Forever-кастомные ID
  могут отличаться, поэтому имена — основной критерий.
]]

local FLASK_NAME_HINTS = {
	"flask of",
	"flask ",
}

local ELIXIR_NAME_HINTS = {
	"elixir of",
	"elixir ",
	"mageblood",
	"shadow power",
	"greater arcane elixir",
	"elixir of the mongoose",
	"elixir of giants",
	"elixir of superior defense",
	"gift of arthas",
}

-- Имена еды: избегаем общих стат-фраз (они есть у Mark of the Wild и т.п.).
local FOOD_NAME_HINTS = {
	"well fed",
	"food",
}

-- Классические food buff spell IDs (частичный список; имена страхуют Forever-вариации).
local FOOD_SPELL_IDS = {
	[19705] = true, [19706] = true, [19708] = true, [19709] = true,
	[19710] = true, [19711] = true, [24799] = true, [24869] = true,
	[25694] = true, [25941] = true, [18125] = true, [18141] = true,
	[22731] = true, [50098] = true,
}

local WEAPON_ENHANCE_HINTS = {
	"sharpen",
	"weightstone",
	"weight stone",
	"wizard oil",
	"mana oil",
	"oil of",
	"consecrated sharpening",
	"elemental sharpening",
	"brilliant wizard",
	"brilliant mana",
	"instigator",
}

local WEAPON_SPELL_IDS = {
	[2823] = true, [2828] = true, [2829] = true, [2830] = true,
	[9900] = true, [16138] = true, [16622] = true,
	[25117] = true, [25118] = true, [25119] = true, [25120] = true,
	[25121] = true, [25122] = true, [25123] = true,
	[28891] = true, [28898] = true,
}

local function lower(s)
	return s and string.lower(s) or ""
end

local function nameMatchesAny(nameLower, hints)
	for _, hint in ipairs(hints) do
		if string.find(nameLower, hint, 1, true) then
			return true
		end
	end
	return false
end

local function auraMatchesHints(auraIndex, hints, idSet)
	if not auraIndex then
		return false
	end
	if idSet then
		for spellId in pairs(auraIndex.bySpellId) do
			if idSet[spellId] then
				return true
			end
		end
	end
	for nameLower in pairs(auraIndex.byName) do
		if nameMatchesAny(nameLower, hints) then
			return true
		end
	end
	return false
end

--- Роль участника: tank | healer | melee | ranged
-- UnitGroupRolesAssigned доступен на modern/Forever API; иначе эвристика по классу.
function ns.Consumables.ResolveRole(member)
	local assigned = member.roleAssigned
	if assigned == "TANK" then
		return "tank"
	elseif assigned == "HEALER" then
		return "healer"
	elseif assigned == "DAMAGER" then
		-- Уточняем melee vs ranged по классу.
		local cf = member.classFile
		if cf == "MAGE" or cf == "WARLOCK" or cf == "HUNTER" or cf == "PRIEST" then
			return "ranged"
		end
		if cf == "DRUID" or cf == "SHAMAN" then
			-- Без спека считаем ranged (safer для расходников кастера); melee-спеки часто танк/хил иначе.
			return "ranged"
		end
		return "melee"
	end

	-- Fallback без назначенной роли.
	local cf = member.classFile
	if cf == "WARRIOR" then
		return "melee"
	elseif cf == "ROGUE" then
		return "melee"
	elseif cf == "HUNTER" or cf == "MAGE" or cf == "WARLOCK" or cf == "PRIEST" then
		return "ranged"
	elseif cf == "PALADIN" or cf == "DRUID" or cf == "SHAMAN" then
		return "healer"
	end
	return "melee"
end

function ns.Consumables.HasFlaskOrElixir(auraIndex)
	-- Flask сам по себе достаточен; иначе ищем хотя бы один battle/guardian elixir по имени.
	if auraMatchesHints(auraIndex, FLASK_NAME_HINTS, nil) then
		return true
	end
	if auraMatchesHints(auraIndex, ELIXIR_NAME_HINTS, nil) then
		return true
	end
	return false
end

function ns.Consumables.HasFood(auraIndex)
	return auraMatchesHints(auraIndex, FOOD_NAME_HINTS, FOOD_SPELL_IDS)
end

function ns.Consumables.HasWeaponEnhancement(auraIndex)
	return auraMatchesHints(auraIndex, WEAPON_ENHANCE_HINTS, WEAPON_SPELL_IDS)
end

--- Нужно ли проверять заточку/масло для роли.
function ns.Consumables.NeedsWeaponEnhancement(role)
	return role == "tank" or role == "melee"
end

function ns.Consumables.EvaluateMember(member)
	local db = ns.db and ns.db.consumables or {}
	if member.scanState == "incomplete" then
		return {
			status = "incomplete",
			role = ns.Consumables.ResolveRole(member),
			missing = {},
		}
	end

	local role = ns.Consumables.ResolveRole(member)
	local missing = {}

	if db.requireFlaskOrElixir ~= false then
		if not ns.Consumables.HasFlaskOrElixir(member.auras) then
			missing[#missing + 1] = { id = "flaskElixir", label = "Flask / Elixir" }
		end
	end

	if db.requireFood ~= false then
		if not ns.Consumables.HasFood(member.auras) then
			missing[#missing + 1] = { id = "food", label = "Food buff" }
		end
	end

	if db.requireWeaponEnhancement ~= false and ns.Consumables.NeedsWeaponEnhancement(role) then
		if not ns.Consumables.HasWeaponEnhancement(member.auras) then
			missing[#missing + 1] = { id = "weapon", label = "Weapon oil / stone" }
		end
	end

	if #missing == 0 then
		return { status = "ready", role = role, missing = missing }
	end
	return { status = "notready", role = role, missing = missing }
end

function ns.Consumables.BuildMissingByType(members)
	local buckets = {
		{
			id = "flaskElixir",
			label = "Flask / Elixir",
			missingNames = {},
			incompleteNames = {},
		},
		{
			id = "food",
			label = "Food buff",
			missingNames = {},
			incompleteNames = {},
		},
		{
			id = "weapon",
			label = "Weapon oil / stone",
			missingNames = {},
			incompleteNames = {},
		},
	}
	local byId = {}
	for _, b in ipairs(buckets) do
		byId[b.id] = b
	end

	for _, m in ipairs(members) do
		local ev = ns.Consumables.EvaluateMember(m)
		if ev.status == "incomplete" then
			for _, b in ipairs(buckets) do
				-- Для weapon — только если роль этого требует.
				if b.id ~= "weapon" or ns.Consumables.NeedsWeaponEnhancement(ev.role) then
					b.incompleteNames[#b.incompleteNames + 1] = m.name
				end
			end
		else
			for _, miss in ipairs(ev.missing) do
				local b = byId[miss.id]
				if b then
					b.missingNames[#b.missingNames + 1] = m.name
				end
			end
		end
	end

	-- Скрываем выключенные категории.
	local db = ns.db and ns.db.consumables or {}
	local out = {}
	for _, b in ipairs(buckets) do
		if b.id == "flaskElixir" and db.requireFlaskOrElixir == false then
			-- skip
		elseif b.id == "food" and db.requireFood == false then
			-- skip
		elseif b.id == "weapon" and db.requireWeaponEnhancement == false then
			-- skip
		else
			out[#out + 1] = b
		end
	end
	return out
end
