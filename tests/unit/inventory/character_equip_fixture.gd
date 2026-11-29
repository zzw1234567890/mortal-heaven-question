extends GutTest
## CharacterEquipFixture —— 装佩结算层（[code]character_equip.gd[/code]）的单元测试装置。[br]
## [br][b]全部依赖走桩[/b]：GSM（境界 + 收藏池）、卡牌系统（按 ID / 按实例反查模板）、
## 绑定管理器（[code]can_bind[/code] / [code]bind_card[/code] / [code]stack_card[/code] /
## [code]remove_binding[/code] / 两个查询口）——本模块的判定与中文文案因此能在不碰
## 真实存档的前提下逐条验证（同 [code]inventory_pill_use_fixture.gd[/code] 的取舍）。[br]
## [br][b]为什么绑定管理器要用「真语义」的桩而不是记录调用[/b]：本模块的活是
## 「问对问题」（槽满 / 同名叠满 / 已绑走各走哪个分支），桩若只记调用、由用例直接
## 断言分支，测的就是用例自己的假设；桩复刻真实的三条 reason 与叠加计数，
## 「槽满时到底给哪句话」才真的被验到了。[br]
## [br][b]原名不带 [code]test_[/code] 前缀[/b]：GUT 不把它当用例收集，只作基类。
##
## 来源: 先例 [code]tests/unit/inventory/inventory_pill_use_fixture.gd[/code]、
## ADR-0013 §关键接口、GDD binding-system.md §1。

const EquipScript := preload("res://src/feature/inventory/character_equip.gd")
const EntriesScript := preload("res://src/feature/inventory/character_equip_entries.gd")

## 卡牌类型（[code]CardTemplate.CardType[/code]）。
const CARD_TYPE_CHARACTER: int = 0
const CARD_TYPE_TECHNIQUE: int = 1
const CARD_TYPE_ARTIFACT: int = 2
const CARD_TYPE_PILL: int = 4
## 绑定位（[code]BindingRecord.BindingSlot[/code]）。
const SLOT_GONGFA: int = 0
const SLOT_FABAO: int = 1

## 测试用的角色实例 ID 段（不与其它测试文件夹具冲突）。
const CHAR_A: int = 7801
const CHAR_B: int = 7802


## GSM 桩——境界（槽位上限缓存用）与收藏池（可装备条目的来源）。
class StubGsm:
	extends Node
	var player: Dictionary = {"realm": 5}
	var collection: Dictionary = {"owned_cards": []}


## 卡牌系统桩——两个反查口（按模板 ID / 按实例 ID）。
class StubCards:
	extends Node
	var templates: Dictionary = {}
	var by_instance: Dictionary = {}

	func get_template(p_card_id: StringName) -> Variant:
		return templates.get(str(p_card_id), null)

	func get_template_by_instance_id(p_card_instance_id: int) -> Variant:
		return by_instance.get(p_card_instance_id, null)


## 绑定管理器桩——复刻真实 [code]BindingManager[/code] 的三条 reason 与叠加语义。[br]
## [br][b]槽位上限由用例显式摆[/b]（[method set_slot_limit]）：真实实现把上限缓存在
## 自己身上（[code]cache_slot_limits[/code]），桩照这个形状来——于是
## 「结算层有没有在装佩前补一次缓存」这件事可以被断言（[member cache_calls]）。
class StubBinding:
	extends Node
	## 每个槽类的上限（[code]cache_slot_limits[/code] 写入）。
	var limits: Dictionary = {SLOT_GONGFA: 1, SLOT_FABAO: 1}
	## 绑定表：[code]binding_id -> {card_instance_id, template_id, character_id,
	## slot_type, slot_index, stack_count, stack_slots, card_name, card_rarity}[/code]。
	var bindings: Dictionary = {}
	## 实例 → 角色（[code]get_character_by_card[/code] 的反查表）。
	var by_card: Dictionary = {}
	## 下一个绑定 ID。
	var next_id: int = 1
	## [code]cache_slot_limits[/code] 调用次数（断言「装佩前补过缓存」）。
	var cache_calls: int = 0
	## [code]remove_binding[/code] 调用记录。
	var removals: Array = []
	## [code]overwrite_binding[/code] 调用记录。[br]
	## [br][b]为什么要记它[/b]：真实的覆盖路径会调
	## [code]card_discard_cb[/code] 把被换下的卡推进弃牌堆——卸下若误走覆盖，
	## 玩家的卡就永久少一张，而界面上只是「卸下了」的样子。记一笔才能断言走对了路。
	var overwrites: Array = []

	func cache_slot_limits(p_realm_level: int) -> void:
		cache_calls += 1
		# 真实实现按境界查表；桩只为「能被调到」留痕（上限由用例摆）。
		limits = limits

	func can_bind(p_character_id: int, p_slot_type: int,
			p_template_id: StringName, p_stack_limit: int = 3) -> Dictionary:
		var same: Variant = _same_template(p_character_id, p_slot_type, p_template_id)
		if same != null:
			if int((same as Dictionary)["stack_count"]) >= p_stack_limit:
				return {"can_bind": false, "can_stack": false,
						"must_overwrite": false, "reason": "stack_limit_reached"}
			return {"can_bind": false, "can_stack": true, "must_overwrite": false,
					"reason": "can_stack"}
		var used: int = _count(p_character_id, p_slot_type)
		if used < int(limits.get(p_slot_type, 1)):
			return {"can_bind": true, "can_stack": false, "must_overwrite": false,
					"reason": "slot_available"}
		return {"can_bind": false, "can_stack": false, "must_overwrite": true,
				"reason": "must_overwrite"}

	func bind_card(p_card_instance_id: int, p_template_id: StringName,
			p_character_id: int, p_slot_type: int, _native: StringName = &"",
			_card_id: StringName = &"") -> Dictionary:
		if by_card.has(p_card_instance_id):
			return {"success": false, "binding_id": -1,
					"reason": "card_already_bound"}
		if _count(p_character_id, p_slot_type) >= int(limits.get(p_slot_type, 1)):
			return {"success": false, "binding_id": -1, "reason": "slot_full"}
		var binding_id: int = next_id
		next_id += 1
		bindings[binding_id] = {
			"binding_id": binding_id, "card_instance_id": p_card_instance_id,
			"card_template_id": p_template_id, "bound_character_id": p_character_id,
			"slot_type": p_slot_type, "slot_index": _count(p_character_id, p_slot_type),
			"stack_count": 1, "stack_slots": [p_card_instance_id],
			"card_name": "", "card_rarity": 0,
		}
		by_card[p_card_instance_id] = p_character_id
		return {"success": true, "binding_id": binding_id, "reason": "bound"}

	func stack_card(p_card_instance_id: int, p_template_id: StringName,
			p_character_id: int, p_stack_limit: int = 3) -> Dictionary:
		var same: Variant = _same_template(p_character_id, -1, p_template_id)
		if same == null:
			return {"stacked": false, "stack_count": 0}
		var record: Dictionary = same
		if int(record["stack_count"]) >= p_stack_limit:
			return {"stacked": false, "stack_count": int(record["stack_count"])}
		record["stack_count"] = int(record["stack_count"]) + 1
		(record["stack_slots"] as Array).append(p_card_instance_id)
		by_card[p_card_instance_id] = p_character_id
		return {"stacked": true, "stack_count": int(record["stack_count"])}

	func get_binding(p_binding_id: int) -> Variant:
		return bindings.get(p_binding_id, null)

	func get_binding_ids_by_character(p_character_id: int) -> Array:
		var out: Array = []
		for key: Variant in bindings.keys():
			if int((bindings[key] as Dictionary)["bound_character_id"]) == p_character_id:
				out.append(int(key))
		return out

	func get_character_by_card(p_card_instance_id: int) -> int:
		return int(by_card.get(p_card_instance_id, -1))

	func remove_binding(p_binding_id: int) -> void:
		removals.append(p_binding_id)
		if not bindings.has(p_binding_id):
			return
		var record: Dictionary = bindings[p_binding_id]
		for card_id: Variant in (record["stack_slots"] as Array):
			by_card.erase(int(card_id))
		bindings.erase(p_binding_id)

	## 覆盖绑定（真实实现会把被换下的卡推进弃牌堆——本模块不该走这条路）。
	func overwrite_binding(p_card_instance_id: int, p_template_id: StringName,
			p_character_id: int, p_slot_index: int, p_slot_type: int,
			_native: StringName = &"", _card_id: StringName = &"") -> Dictionary:
		overwrites.append([p_card_instance_id, p_character_id, p_slot_index])
		return {"success": true, "binding_id": -1, "reason": "overwritten"}

	## 同名同槽的既有绑定（跨槽不算——功法位与法宝位各自叠）。
	func _same_template(p_character_id: int, p_slot_type: int,
			p_template_id: StringName) -> Variant:
		for key: Variant in bindings.keys():
			var record: Dictionary = bindings[key]
			if int(record["bound_character_id"]) != p_character_id:
				continue
			if p_slot_type >= 0 and int(record["slot_type"]) != p_slot_type:
				continue
			if String(record["card_template_id"]) == String(p_template_id):
				return record
		return null

	## 某角色某槽类已占的槽数。
	func _count(p_character_id: int, p_slot_type: int) -> int:
		var used: int = 0
		for key: Variant in bindings.keys():
			var record: Dictionary = bindings[key]
			if int(record["bound_character_id"]) == p_character_id \
					and int(record["slot_type"]) == p_slot_type:
				used += 1
		return used


var gsm: StubGsm = null
var cards: StubCards = null
var binding: StubBinding = null
var equip: RefCounted = null


func before_each() -> void:
	gsm = StubGsm.new()
	cards = StubCards.new()
	binding = StubBinding.new()
	add_child_autofree(gsm)
	add_child_autofree(cards)
	add_child_autofree(binding)
	equip = EquipScript.new(gsm, cards, binding)
	# 两块角色模板：既有名字查得到，也保证「查无此位道友」只在该出现时出现。
	add_character_template(CHAR_A, "lin_yuan", "林渊")
	add_character_template(CHAR_B, "su_qing", "苏晴")


## 造一件功法 / 法宝模板（[param p_card_type] 决定进哪个槽）。
func add_item_template(p_template_id: String, p_name: String, p_card_type: int,
		p_rarity: int = 3, p_stack_limit: int = 3) -> void:
	cards.templates[p_template_id] = {
		"card_id": p_template_id, "name": p_name, "type": p_card_type,
		"rarity": p_rarity, "stack_limit": p_stack_limit,
		"native_owner": "", "cost": 0,
	}


## 造一名角色的模板（[code]get_template_by_instance_id[/code] 的反查用）。
func add_character_template(p_instance_id: int, p_template_id: String,
		p_name: String) -> void:
	cards.by_instance[p_instance_id] = {
		"card_id": p_template_id, "name": p_name, "type": CARD_TYPE_CHARACTER,
		"rarity": 4, "base_hp": 10, "base_attack": 3,
	}


## 往收藏池放一张卡（可装备条目的来源；返回实例 ID）。
func own_card(p_template_id: String, p_instance_id: int) -> int:
	var owned: Array = gsm.collection["owned_cards"]
	owned.append({"card_instance_id": p_instance_id, "template_id": p_template_id,
			"count": 1})
	return p_instance_id


## 摆某槽类的上限（桩的 [code]cache_slot_limits[/code] 不改它——上限是数据）。
func set_slot_limit(p_slot_type: int, p_limit: int) -> void:
	binding.limits[p_slot_type] = p_limit


## 行囊条目（[code]CharacterEquipRows[/code] / 结算层共用的形状）。[br]
## [br][b]名字默认留空[/b]：留空时结算层回退到模板名——这与真实条目偶尔缺名
## （老存档）时的行为一致；要测「条目名优先」的用例显式传 [param p_name]。
func entry(p_template_id: String, p_instance_ids: Array,
		p_card_type: int = CARD_TYPE_TECHNIQUE, p_name: String = "") -> Dictionary:
	return {
		"name": p_name,
		"count": p_instance_ids.size(), "card_type": p_card_type,
		"template_id": p_template_id, "instance_ids": p_instance_ids,
	}
