## CharacterEquip 结算面（继承链第二段）——[b]映射 / 装佩 / 卸下 / 内部辅助[/b]。
##
## [b]本层职责[/b]：本模块的全部行为。[br]
##   · 类型 → 槽位映射（[method slot_type_of] / [method is_equippable] / [method slot_name] /
##     [method type_name]）——纯函数，面板与结算层共用这一份；[br]
##   · 装佩（[method equip]）——五道门全过才开始写；走 [code]bind_card[/code] /
##     [code]stack_card[/code] 公开面，本模块[b]不碰存档[/b]；[br]
##   · 卸下（[method unequip]）——走 [method BindingManager.remove_binding]（[b]不是[/b]覆盖
##     路径：只有覆盖会调 [code]card_discard_cb[/code] 把卡推进弃牌堆）；[br]
##   · 内部辅助——挑空闲实例（[method _first_free_instance]）、两条结果翻译
##     （[method _bound] / [method _stacked]）、按当前境界补槽位上限缓存
##     （[method _cache_slot_limits]）、模板与绑定记录的取名（[method _character_name] /
##     [method _character_card_id] / [method _character_template] / [method _template_of] /
##     [method _binding_name]）、静态的 [method _stack_limit] / [method _failed]；[br]
##   · 三个解析口（[method _resolve_gsm] / [method _resolve_card_system] /
##     [method _resolve_binding_manager]）与静态的 [method _autoload]——[method _resolve_binding_manager]
##     是拒绝用例的[b]覆写点[/b]，名字不得动。
##
## [b]本层为什么在链尾之前[/b]：装佩与卸下要调本段的一整组辅助与链首段的常量；而链尾的
## 构造与后置注入只做赋值、不调任何方法——被调方全在本段或祖先段，链序自洽。
##
## 来源: ADR-0013 §关键接口、ADR-0031 §2、GDD binding-system.md §1、
## 先例 [code]inventory_pill_use.gd[/code]（意图 → 结算 → 文案）。

extends "res://src/feature/inventory/character_equip_contract.gd"


## 卡牌类型 → 绑定位类型（不可装佩返回 -1）。[br]
## [br]功法卡进功法位、法宝卡进法宝位——本模块不自立规则，只做这一层翻译。
static func slot_type_of(p_card_type: int) -> int:
	match p_card_type:
		CARD_TYPE_TECHNIQUE:
			return SLOT_GONGFA
		CARD_TYPE_ARTIFACT:
			return SLOT_FABAO
	return -1


## 这张卡能不能装佩（面板据此决定「这一行是否可拖动」）。
static func is_equippable(p_card_type: int) -> bool:
	return slot_type_of(p_card_type) >= 0


## 绑定位类型 → 中文名（未登记返回空串，不臆造词条）。
static func slot_name(p_slot_type: int) -> String:
	return str(SLOT_NAMES.get(p_slot_type, ""))


# ═══════════════════════════════════════════════════════════════════════════════
# 对外：装佩 / 卸下
# ═══════════════════════════════════════════════════════════════════════════════

## 把一条条目装到某位道友身上。[br]
## [br][param p_entry] 行囊条目（需含 [code]card_type[/code] / [code]template_id[/code] /
## [code]instance_ids[/code]——与 [code]InventoryModel.category_entries[/code] 同形）。[br]
## [br][param p_character_id] 目标角色的[b]卡牌实例 ID[/b]（角色位上的那个 ID——与
## [code]DeployRosterReader[/code] 的 [code]character_id[/code] 同一口径）。[br]
## [br][b]返回[/b]: [code]{ok, changed, message}[/code]——[code]changed[/code] 为真
## 表示绑定表真的动了（面板据此刷新）。[br]
## [br][b]校验全在动手之前[/b]：类型、实例、模板、角色、槽位五道门全过才开始写——
## 任何一道没过，绑定表一字未动。
func equip(p_entry: Dictionary, p_character_id: int) -> Dictionary:
	var slot_type: int = slot_type_of(int(p_entry.get("card_type", -1)))
	if slot_type < 0:
		return _failed(TEXT_NOT_EQUIPPABLE)
	var manager: Node = _resolve_binding_manager()
	if manager == null:
		return _failed(TEXT_LINK_MISSING)
	var item_name: String = str(p_entry.get("name", ""))
	var template_id: StringName = StringName(str(p_entry.get("template_id", "")))
	var template: Variant = _template_of(template_id)
	if template == null:
		return _failed(TEXT_NO_TEMPLATE)
	if item_name.strip_edges().is_empty():
		item_name = str(template.get("name"))
	var instance_id: int = _first_free_instance(manager, p_entry.get("instance_ids", []))
	if instance_id < 0:
		return _failed(TEXT_NO_INSTANCE)
	var character_name: String = _character_name(p_character_id)
	if character_name.is_empty():
		return _failed(TEXT_NO_CHARACTER)
	_cache_slot_limits(manager)
	var character_card_id: StringName = _character_card_id(p_character_id)
	var native_owner: StringName = StringName(str(template.get("native_owner")))
	var probe: Dictionary = manager.call(&"can_bind", p_character_id, slot_type,
			template_id, _stack_limit(template))
	if bool(probe.get("can_bind", false)):
		return _bound(manager.call(&"bind_card", instance_id, template_id,
				p_character_id, slot_type, native_owner, character_card_id),
				item_name, character_name, slot_type)
	if bool(probe.get("can_stack", false)):
		return _stacked(manager.call(&"stack_card", instance_id, template_id,
				p_character_id, _stack_limit(template)), item_name, character_name)
	if str(probe.get("reason", "")) == "stack_limit_reached":
		return _failed(TEXT_ALREADY_THERE % item_name)
	return _failed(TEXT_SLOT_FULL % [character_name, slot_name(slot_type)])


## 从某位道友身上卸下一件（该绑定整叠卸下，卡原样退回行囊）。[br]
## [br][param p_binding_id] 绑定 ID（来自
## [code]BindingManager.get_binding_ids_by_character[/code]）。[br]
## [br][b]返回[/b]: [code]{ok, changed, message}[/code]。
func unequip(p_binding_id: int) -> Dictionary:
	var manager: Node = _resolve_binding_manager()
	if manager == null:
		return _failed(TEXT_LINK_MISSING)
	var record: Variant = manager.call(&"get_binding", p_binding_id)
	if record == null:
		return _failed(TEXT_NOT_BOUND)
	var item_name: String = _binding_name(record)
	var character_name: String = _character_name(int(record.get(&"bound_character_id")))
	manager.call(&"remove_binding", p_binding_id)
	var slot: int = int(record.get(&"slot_type"))
	return {
		"ok": true,
		"changed": true,
		"message": "「%s」已从 %s 身上卸下，回到行囊（%s位空出）。"
				% [item_name, character_name, slot_name(slot)],
	}


# ═══════════════════════════════════════════════════════════════════════════════
# 内部
# ═══════════════════════════════════════════════════════════════════════════════

## 首个[b]尚未绑定[/b]的实例 ID（全被绑走时返回 -1）。[br]
## [br][b]为什么要挑[/b]：同名多张时进列表的是一行「名称 ×N」，但能装上身的是
## 其中一张具体的卡——已装在别人身上的那张再装一次会被绑定系统按
## [code]card_already_bound[/code] 拒绝。
func _first_free_instance(p_manager: Node, p_instance_ids: Variant) -> int:
	if not (p_instance_ids is Array):
		return -1
	for raw: Variant in (p_instance_ids as Array):
		var instance_id: int = int(raw)
		if instance_id <= 0:
			continue
		if int(p_manager.call(&"get_character_by_card", instance_id)) < 0:
			return instance_id
	return -1


## 装佩结果 → 对外形状（[code]bind_card[/code] 的 [code]{success, reason}[/code] 翻译成中文）。
func _bound(p_result: Dictionary, p_item_name: String, p_character_name: String,
		p_slot_type: int) -> Dictionary:
	if not bool(p_result.get("success", false)):
		return _failed(TEXT_BIND_FAILED % p_item_name)
	return {
		"ok": true,
		"changed": true,
		"message": "「%s」已装入 %s 的%s位。" % [p_item_name, p_character_name,
				slot_name(p_slot_type)],
	}


## 叠层结果 → 对外形状（[code]stack_card[/code] 的 [code]{stacked, stack_count}[/code]）。
func _stacked(p_result: Dictionary, p_item_name: String,
		p_character_name: String) -> Dictionary:
	if not bool(p_result.get("stacked", false)):
		return _failed(TEXT_ALREADY_THERE % p_item_name)
	return {
		"ok": true,
		"changed": true,
		"message": "「%s」已叠加到 %s 身上（现共 %d 张）。" % [p_item_name,
				p_character_name, int(p_result.get("stack_count", 1))],
	}


## 按当前境界补一次槽位上限缓存（幂等读——见类文档「槽位上限要先缓存」）。
func _cache_slot_limits(p_manager: Node) -> void:
	if not p_manager.has_method(&"cache_slot_limits"):
		return
	var store: Node = _resolve_gsm()
	if store == null:
		return
	var player: Variant = store.get("player")
	if not (player is Dictionary):
		return
	p_manager.call(&"cache_slot_limits", int((player as Dictionary).get("realm", 1)))


## 角色的显示名——模板查不到返回空串（调用方据此走「查无此位道友」）。
func _character_name(p_character_id: int) -> String:
	var template: Variant = _character_template(p_character_id)
	return str(template.get("name")) if template != null else ""


## 角色的 [code]card_id[/code]（本命判定用；查不到返回空串——本命加成不成立，不影响装佩）。
func _character_card_id(p_character_id: int) -> StringName:
	var template: Variant = _character_template(p_character_id)
	return StringName(str(template.get("card_id"))) if template != null else &""


## 按角色实例 ID 取模板——卡牌系统缺失 / 实例不在名册时返回 null。
func _character_template(p_character_id: int) -> Variant:
	var system: Node = _resolve_card_system()
	if system == null or not system.has_method(&"get_template_by_instance_id"):
		return null
	return system.call(&"get_template_by_instance_id", p_character_id)


## 按 [code]template_id[/code] 查模板——卡牌系统缺失 / ID 为空时返回 null。
func _template_of(p_template_id: StringName) -> Variant:
	if str(p_template_id).is_empty():
		return null
	var system: Node = _resolve_card_system()
	if system == null or not system.has_method(&"get_template"):
		return null
	return system.call(&"get_template", p_template_id)


## 绑定记录的显示名（记录自带 [code]card_name[/code]；空则回退模板名）。
func _binding_name(p_record: Variant) -> String:
	var name: String = str(p_record.get(&"card_name"))
	if not name.strip_edges().is_empty():
		return name
	var template: Variant = _template_of(StringName(str(p_record.get(&"card_template_id"))))
	return str(template.get("name")) if template != null else "无名之物"


## 同名叠加上限（模板未声明时取默认值）。
static func _stack_limit(p_template: Variant) -> int:
	var raw: Variant = p_template.get("stack_limit")
	var limit: int = int(raw) if raw != null else DEFAULT_STACK_LIMIT
	return limit if limit > 0 else DEFAULT_STACK_LIMIT


## 失败结果（绑定表一字未动——[code]changed[/code] 恒为假）。
static func _failed(p_message: String) -> Dictionary:
	return {"ok": false, "changed": false, "message": p_message}


## GSM——注入优先，否则 Autoload 查找（只读境界，不写存档）。
func _resolve_gsm() -> Node:
	if gsm != null:
		return gsm
	return _autoload(&"GameStateManager")


## 卡牌系统——同上。
func _resolve_card_system() -> Node:
	if card_system != null:
		return card_system
	return _autoload(&"CardSystem")


## 绑定系统——同上（缺失时装佩链路整体退化为「未就绪」，不崩）。
func _resolve_binding_manager() -> Node:
	if binding_manager != null:
		return binding_manager
	return _autoload(&"BindingManager")


## Autoload 动态查找（无 SceneTree / 未注册时返回 null，不抛错）。
static func _autoload(p_node_name: StringName) -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(String(p_node_name)))


## 词条口径的转发（面板与测试读中文类型名时不各自引 Catalog）。
static func type_name(p_card_type: int) -> String:
	return CatalogScript.card_type_name(p_card_type)
