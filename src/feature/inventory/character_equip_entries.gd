extends RefCounted
## CharacterEquipEntries —— 角色「功法 / 法宝」条目的读取投影（已装备 + 可装备）。[br]
## [br][b]为什么单独一处[/b]：装佩条目的读法要跨三个域——绑定表（已装备的）、收藏池
## （可装的）、模板注册表（名字/稀有度/槽位归属），而 [CharacterStatusModel] 已贴着
## 300 行软上限；把这块读法塞进去只会让它越过上限（同
## [code]character_roster.gd[/code] / [code]character_status_rows.gd[/code] 的拆分先例）。[br]
## [br][b]依赖全部由参数传入[/b]：本模块不查 Autoload、不持有引用——解析与降级留在
## 模型那一层（[code]CharacterStatusModel._resolve_*[/code]），这里只做纯读。[br]
## [br][b]两段、一个形状[/b]：先「已装备」（来自绑定表，带 [code]binding_id[/code]），
## 后「可装备」（来自收藏池，只收[b]尚未被任何人绑走[/b]的实例），两者字段同形——
## 面板渲染一种行、拖拽一种载荷，不必分两套。[br]
## [br][b]为什么排除已绑走的实例[/b]：同名两张功法会合并成一行「名称 ×2」，但能装上身
## 的是其中具体的一张；已被别人装走的那张再装一次会被绑定系统按
## [code]card_already_bound[/code] 拒绝——在读取阶段就把它排除，界面不会给出一个
## 点了必然失败的选项。[br]
## [br][b]占用状态逐张反查[/b]：绑定表只有「按角色查绑定」的公开面，没有「全量实例 →
## 角色」的枚举口；而 [code]get_character_by_card[/code] 正是 O(1) 的反查口。
## 逐张问一遍，比为了读一次界面去扩绑定系统的公开面划算（本轮硬约束：绑定目录
## 一个字节不改）。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：全静态纯函数，不 new 节点、不写任何数据。[br]
## [br][b]文案本地化豁免[/b]：与 character_status_model / inventory_catalog 同源口径。[br]
##
## 来源: ADR-0013 §关键接口、GDD binding-system.md §1 绑定数据结构、
## GDD card-system.md §卡牌类型、ADR-0031 §2、先例 [code]character_roster.gd[/code]
## 与 [code]deploy_roster_reader.gd[/code]。

## 词条口径（类型/稀有度中文名——本模块不另立词表）。
const CatalogScript := preload("res://src/feature/inventory/inventory_catalog.gd")

## [code]BindingRecord.BindingSlot[/code] / [code]CardTemplate.CardType[/code] 的字面值
## （同 [code]InventoryCatalog.CATEGORIES[/code] 的注记：不引那两个类，模板系统尚未
## 加载时本模块也要能解析）。
const SLOT_GONGFA: int = 0
const SLOT_FABAO: int = 1
const CARD_TYPE_TECHNIQUE: int = 1
const CARD_TYPE_ARTIFACT: int = 2


## 绑定位类型 → 该槽收纳的卡牌类型（未登记返回 -1）。
static func slot_card_type(p_slot_type: int) -> int:
	match p_slot_type:
		SLOT_GONGFA:
			return CARD_TYPE_TECHNIQUE
		SLOT_FABAO:
			return CARD_TYPE_ARTIFACT
	return -1


## 某角色某槽类的全部条目——已装备在前、可装备在后。[br]
## [br][b]返回[/b]: Array[Dictionary]，每项
## [code]{name, rarity, rarity_name, card_type, type_name, template_id, instance_ids,
## count, equipped, binding_id}[/code]。[br]
## [br][code]equipped[/code] 为真时 [code]binding_id[/code] 是该绑定的 ID（卸下要用它）；
## 为假时恒为 [code]-1[/code]。[br]
## [br]槽位类型不合法 / 角色 ID 无效 → 空数组（调用方走空态）。
static func entries(p_gsm: Node, p_card_system: Node, p_binding_manager: Node,
		p_character_id: int, p_slot_type: int) -> Array:
	var card_type: int = slot_card_type(p_slot_type)
	if card_type < 0 or p_character_id < 0:
		return []
	var out: Array = equipped_entries(p_card_system, p_binding_manager,
			p_character_id, p_slot_type)
	out.append_array(equippable_entries(p_gsm, p_card_system, p_binding_manager,
			card_type))
	return out


## 已装备的条目（来自绑定表，按稀有度降序 → 名称升序）。[br]
## [br][b]槽类筛选在本处[/b]：绑定表的查询接口按角色给全部绑定，功法与法宝混在一份
## 列表里——按 [code]slot_type[/code] 一筛即可，不必给绑定系统加查询接口。[br]
## [br][b]叠加照实计[/b]：一条绑定可能压着同名的多张（[code]stack_count[/code]），
## 显示为一件、[code]count[/code] 记实张数（卸下是整叠卸下，见结算层）。
static func equipped_entries(p_card_system: Node, p_binding_manager: Node,
		p_character_id: int, p_slot_type: int) -> Array:
	if p_binding_manager == null \
			or not p_binding_manager.has_method(&"get_binding_ids_by_character"):
		return []
	var ids: Variant = p_binding_manager.call(&"get_binding_ids_by_character", p_character_id)
	if not (ids is Array):
		return []
	var out: Array = []
	# duplicate：该查询承诺返回内部引用（零分配查询），追加/删除会破坏三索引一致性。
	for raw_id: Variant in (ids as Array).duplicate():
		var record: Variant = _record_of(p_binding_manager, int(raw_id))
		if record == null or int(record.get(&"slot_type")) != p_slot_type:
			continue
		out.append(_equipped_entry(record, p_card_system))
	out.sort_custom(CatalogScript.sort_desc_by_rarity)
	return out


## 可装备的条目（收藏池里该类型、且尚未被任何人绑走的实例，按同名合并）。[br]
## [br]排序同已装备段（稀有度降序 → 名称升序）——两段共用同一个比较器，
## 「紫色在前」这条观感在两段之间不会翻转。
static func equippable_entries(p_gsm: Node, p_card_system: Node,
		p_binding_manager: Node, p_card_type: int) -> Array:
	var owned: Variant = _owned_cards(p_gsm)
	if not (owned is Array) or p_card_system == null:
		return []
	var merged: Dictionary = {}
	var order: Array = []
	for raw: Variant in (owned as Array):
		if not (raw is Dictionary):
			continue
		var instance: Dictionary = raw
		var template: Variant = _template_of(p_card_system,
				str(instance.get("template_id", "")))
		if template == null or int(template.get("type")) != p_card_type:
			continue
		var instance_id: int = int(instance.get("card_instance_id",
				instance.get("instance_id", -1)))
		# 缺 ID 的脏条目（旧存档 / 手改）不进列表——它指不到可装的对象。
		if instance_id <= 0 or is_bound(p_binding_manager, instance_id):
			continue
		var key: String = str(template.get("card_id"))
		if not merged.has(key):
			merged[key] = {
				"name": str(template.get("name")),
				"rarity": int(template.get("rarity")),
				"rarity_name": CatalogScript.rarity_name(int(template.get("rarity"))),
				"card_type": p_card_type,
				"type_name": CatalogScript.card_type_name(p_card_type),
				"template_id": key,
				"instance_ids": [],
				"count": 0,
				"equipped": false,
				"binding_id": -1,
			}
			order.append(key)
		var bucket: Dictionary = merged[key]
		bucket["count"] = int(bucket["count"]) + 1
		(bucket["instance_ids"] as Array).append(instance_id)
	var out: Array = []
	for key: Variant in order:
		out.append(merged[key])
	out.sort_custom(CatalogScript.sort_desc_by_rarity)
	return out


## 某实例是否已被装在某位角色身上（见类文档「占用状态逐张反查」）。[br]
## [br][b]依赖缺失时返回 false[/b]：读不到绑定表时宁可把条目列出来（装的时候会被
## 结算层按真实状态拒绝并给出中文原因），也不要静默少列一行。
static func is_bound(p_binding_manager: Node, p_instance_id: int) -> bool:
	if p_binding_manager == null \
			or not p_binding_manager.has_method(&"get_character_by_card"):
		return false
	return int(p_binding_manager.call(&"get_character_by_card", p_instance_id)) >= 0


# ═══════════════════════════════════════════════════════════════════════════════
# 内部
# ═══════════════════════════════════════════════════════════════════════════════

## 绑定记录 → 已装备条目（名字优先取记录自带的 [code]card_name[/code]，缺则回退模板名）。
static func _equipped_entry(p_record: Variant, p_card_system: Node) -> Dictionary:
	var template_id: String = str(p_record.get(&"card_template_id"))
	var template: Variant = _template_of(p_card_system, template_id)
	var name: String = str(p_record.get(&"card_name"))
	if name.strip_edges().is_empty():
		name = str(template.get("name")) if template != null else template_id
	var rarity: int = int(p_record.get(&"card_rarity"))
	if rarity <= 0 and template != null:
		rarity = int(template.get("rarity"))
	var card_type: int = int(template.get("type")) if template != null else -1
	return {
		"name": name,
		"rarity": rarity,
		"rarity_name": CatalogScript.rarity_name(rarity),
		"card_type": card_type,
		"type_name": CatalogScript.card_type_name(card_type),
		"template_id": template_id,
		"instance_ids": _ints(p_record.get(&"stack_slots")),
		"count": maxi(int(p_record.get(&"stack_count")), 1),
		"equipped": true,
		"binding_id": int(p_record.get(&"binding_id")),
	}


## 按 [code]binding_id[/code] 取绑定记录（查不到返回 null）。
static func _record_of(p_binding_manager: Node, p_binding_id: int) -> Variant:
	if not p_binding_manager.has_method(&"get_binding"):
		return null
	return p_binding_manager.call(&"get_binding", p_binding_id)


## [code]collection.owned_cards[/code] 原始值——任一层缺失返回 null。
static func _owned_cards(p_gsm: Node) -> Variant:
	if p_gsm == null:
		return null
	var collection: Variant = p_gsm.get("collection")
	if not (collection is Dictionary):
		return null
	return (collection as Dictionary).get("owned_cards", null)


## 按 [code]template_id[/code] 查模板——卡牌系统缺失 / ID 为空时返回 null。[br]
## [br]模板 ID 经 JSON 往返后是 String，故显式转 [code]StringName[/code] 再查
## （先例 [code]inventory_model._template_of[/code]）。
static func _template_of(p_card_system: Node, p_template_id: String) -> Variant:
	if p_template_id.is_empty() or p_card_system == null:
		return null
	if not p_card_system.has_method(&"get_template"):
		return null
	return p_card_system.call(&"get_template", StringName(p_template_id))


## 宽松转 int 数组（跳过非整型与重复）。
static func _ints(p_raw: Variant) -> Array:
	var out: Array = []
	if not (p_raw is Array):
		return out
	for raw: Variant in (p_raw as Array):
		var value: int = int(raw)
		if value >= 0 and not out.has(value):
			out.append(value)
	return out
