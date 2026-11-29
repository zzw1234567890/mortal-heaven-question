class_name CombatEquipBridge
extends RefCounted
## CombatEquipBridge —— 战斗拖拽的「装佩 / 卸下」结算适配层。[br]
## [br][b]职责[/b]：把战斗侧的两句话翻译成结算层能听懂的形状——[br]
##   · 「手上这张卡装给这个角色」→ [code]CharacterEquip.equip[/code]；[br]
##   · 「这个角色这一格卸下来」→ 先读绑定记录拿卡实例 ID，再
##     [code]CharacterEquip.unequip[/code]。[br]
## [br][b]不新开第二套结算[/b]：能不能装、为什么不能装、装完说什么，全部原样来自
## [code]character_equip.gd[/code]（五道门 + 中文拒绝原因 + 只走
## [code]BindingManager[/code] 公开面）。本模块只做[b]取数翻译[/b]。[br]
## [br][b]手牌的两处增减在这里[/b]：装佩 = 卡离开手牌（[b]不进弃牌堆[/b]——
## 它不是打出），卸下 = 卡回到手牌（原样退回）。两者都走
## [code]CombatSystem[/code] 的公开面，本模块不碰三堆牌的内部。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：全只读现查，不缓存名册 / 绑定 / 模板。[br]
## [br][b]文案本地化豁免[/b]：与 [code]character_equip[/code] 同源口径。[br]
##
## 来源: ADR-0013 §关键接口、ADR-0031 §2、GDD binding-system.md §1、
## GDD card-system.md §卡牌类型、design/ux/interaction-patterns.md §装备拖拽（Equip Drag）。

## 结算层（复用——本模块不重写任何一条判定）。
const EquipScript := preload("res://src/feature/inventory/character_equip.gd")

## 依赖（全部可后置注入——生产路径在 Autoload 就绪后接上）。
var combat: Node = null
var card_system: Node = null
var binding_manager: Node = null
var gsm: Node = null


## 注入依赖（战斗系统用于手牌的取 / 还）。
func setup(p_combat: Node, p_card_system: Node, p_binding_manager: Node,
		p_gsm: Node = null) -> void:
	combat = p_combat
	card_system = p_card_system
	binding_manager = p_binding_manager
	gsm = p_gsm


# ═══════════════════════════════════════════════════════════════════════════════
# 对外：装佩 / 卸下
# ═══════════════════════════════════════════════════════════════════════════════

## 这张卡能不能装佩（功法 / 法宝才进「装」分支——其余卡照旧出牌）。[br]
## [br][b]判据转发结算层的映射[/b]（[code]slot_type_of[/code]），不另写一份类型表。
func is_equippable_card(p_card_instance_id: int) -> bool:
	return slot_type_of_card(p_card_instance_id) >= 0


## 这张卡进哪个槽（不可装佩返回 -1）。
func slot_type_of_card(p_card_instance_id: int) -> int:
	var template: Variant = _template_of(p_card_instance_id)
	if template == null:
		return -1
	return int(EquipScript.slot_type_of(int(template.get("type"))))


## 把手牌里的这张卡装到某位道友身上。[br]
## [br][b]卡不离手就什么也没发生[/b]：结算成功（[code]ok[/code] 且 [code]changed[/code]）
## 才把手牌里那一张取走——失败时手牌一字未动，玩家看得见卡还在。
## [br][param p_card_instance_id] 手牌里的卡实例 ID。[br]
## [param p_character_id] 目标角色的卡实例 ID。[br]
## [b]返回[/b]: [code]{ok, changed, message}[/code]（结算层原样转发）。
func equip_from_hand(p_card_instance_id: int, p_character_id: int) -> Dictionary:
	var template: Variant = _template_of(p_card_instance_id)
	if template == null:
		return _failed(EquipScript.TEXT_NO_TEMPLATE)
	var result: Dictionary = _equip().call(&"equip", {
		"name": str(template.get("name")),
		"card_type": int(template.get("type")),
		"template_id": str(template.get("card_id")),
		"instance_ids": [p_card_instance_id],
	}, p_character_id)
	if _succeeded(result):
		_take_from_hand(p_card_instance_id)
	return result


## 某槽位格上绑着的绑定 ID（空位 / 越界 / 绑定系统缺失返回 -1）。[br]
## [br][b]为什么按 [code]slot_index[/code] 排序取第 N 条[/b]：卡面第 N 格图标必须与
## 「第 N 条绑定」是同一件东西——槽位可能被卸出空洞（先装 A 再装 B 再卸 A，
## B 占着 1 号），故不能按记录顺序数。
func binding_at_slot(p_character_id: int, p_slot_type: int,
		p_slot_index: int) -> int:
	if p_slot_index < 0:
		return -1
	var matched: Array = _slots_of(p_character_id, p_slot_type)
	if p_slot_index >= matched.size():
		return -1
	return int((matched[p_slot_index] as Dictionary).get("binding_id", -1))


## 把某一条绑定卸下，卡原样回到手牌。[br]
## [br][b]先读记录再卸[/b]：卸下之后绑定记录就没了，卡实例 ID 只能在动手前取。[br]
## [b]返回[/b]: [code]{ok, changed, message}[/code]。
func unequip_to_hand(p_binding_id: int) -> Dictionary:
	var manager: Node = _binding_manager()
	if manager == null:
		return _failed(EquipScript.TEXT_LINK_MISSING)
	var record: Variant = manager.call(&"get_binding", p_binding_id)
	if record == null:
		return _failed(EquipScript.TEXT_NOT_BOUND)
	var card_instance_id: int = int(record.get(&"card_instance_id"))
	var result: Dictionary = _equip().call(&"unequip", p_binding_id)
	if _succeeded(result):
		_return_to_hand(card_instance_id)
	return result


## 卡名（幽灵上的文字；查不到返回空串——调用方以 ID 兜底）。
func card_name_of(p_card_instance_id: int) -> String:
	var template: Variant = _template_of(p_card_instance_id)
	return str(template.get("name")) if template != null else ""


## 某槽类已占的格——[code][{binding_id, slot_index}][/code]，按 [code]slot_index[/code] 升序。
func _slots_of(p_character_id: int, p_slot_type: int) -> Array:
	var manager: Node = _binding_manager()
	if manager == null or p_character_id < 0:
		return []
	if not manager.has_method(&"get_binding_ids_by_character") \
			or not manager.has_method(&"get_binding"):
		return []
	var ids: Variant = manager.call(&"get_binding_ids_by_character", p_character_id)
	if not (ids is Array):
		return []
	var matched: Array = []
	# duplicate：该查询承诺返回内部引用（零分配查询），排序会就地改到它。
	for raw: Variant in (ids as Array).duplicate():
		var record: Variant = manager.call(&"get_binding", int(raw))
		if record == null or int(record.get(&"slot_type")) != p_slot_type:
			continue
		matched.append({"binding_id": int(raw),
				"slot_index": int(record.get(&"slot_index"))})
	matched.sort_custom(_by_slot_index)
	return matched


## 按 [code]slot_index[/code] 升序（同序时按绑定 ID——结果确定，测试可断言）。
static func _by_slot_index(p_a: Dictionary, p_b: Dictionary) -> bool:
	var left: int = int(p_a.get("slot_index", 0))
	var right: int = int(p_b.get("slot_index", 0))
	if left == right:
		return int(p_a.get("binding_id", 0)) < int(p_b.get("binding_id", 0))
	return left < right


## 手牌取走一张（不进弃牌堆——战斗系统缺失时静默跳过，不阻塞结算）。
func _take_from_hand(p_card_instance_id: int) -> void:
	if combat != null and combat.has_method(&"take_card_from_hand"):
		combat.call(&"take_card_from_hand", p_card_instance_id)


## 手牌放回一张（战斗系统缺失时静默跳过）。
func _return_to_hand(p_card_instance_id: int) -> void:
	if p_card_instance_id < 0:
		return
	if combat != null and combat.has_method(&"return_card_to_hand"):
		combat.call(&"return_card_to_hand", p_card_instance_id)


## 结算结果是否真的改动了绑定表（两个位都为真才算成功）。
static func _succeeded(p_result: Dictionary) -> bool:
	return bool(p_result.get("ok", false)) and bool(p_result.get("changed", false))


static func _failed(p_message: String) -> Dictionary:
	return {"ok": false, "changed": false, "message": p_message}


## 结算层实例（依赖现注入——本模块不持有它，免得两处各存一份依赖）。
func _equip() -> RefCounted:
	return EquipScript.new(_gsm(), _card_system(), _binding_manager())


## 卡牌模板——卡牌系统缺失 / 实例未知时返回 null。
func _template_of(p_card_instance_id: int) -> Variant:
	if p_card_instance_id < 0:
		return null
	var system: Node = _card_system()
	if system == null or not system.has_method(&"get_template_by_instance_id"):
		return null
	return system.call(&"get_template_by_instance_id", p_card_instance_id)


## GSM——注入优先，否则 Autoload 查找。
func _gsm() -> Node:
	return gsm if gsm != null else _autoload(&"GameStateManager")


## 卡牌系统——同上。
func _card_system() -> Node:
	return card_system if card_system != null else _autoload(&"CardSystem")


## 绑定系统——同上（缺失时装佩链路整体退化为「未就绪」，不崩）。
func _binding_manager() -> Node:
	return binding_manager if binding_manager != null else _autoload(&"BindingManager")


## Autoload 动态查找（无 SceneTree / 未注册时返回 null，不抛错）。
static func _autoload(p_node_name: StringName) -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(String(p_node_name)))
