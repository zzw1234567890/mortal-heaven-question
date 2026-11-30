extends RefCounted
## CombatHoverInfo —— 战斗悬停的[b]取数层[/b]（命中结果 → 可读的浮窗行）。[br]
## [br][b]职责[/b]：拿交互层的命中结果（[code]{card_id, enemy_id, ally_id, slot}[/code]），
## 按「槽位 > 角色 > 手牌」的优先级取数，交给 [code]combat_tooltip_text.gd[/code]
## 的纯函数拼行。三个悬停的内容差异就在这里分流：[br]
##   · 槽位格 → 只写那一件（[method _slot_lines]）；[br]
##   · 角色卡 → 全部属性 + 汇总加成（[method _character_lines]）；[br]
##   · 手牌 → 卡名 / 类型与费用 / 描述 / 每条效果（[method _hand_lines]）。[br]
## [br][b]为什么单独一层[/b]：输入层只该知道「光标落在谁身上」，不该同时认识卡牌模板、
## 战斗状态表与绑定表三件依赖（同 [code]combat_equip_gesture.gd[/code] 的拆分口径）。[br]
## [br][b]信息不足不猜[/b]：取不到的行直接不写——不印「攻击 +0」「回复 0 点生命」。同一个
## 角色卡在战斗里[b]没有行动力[/b]（那是探索域的度量，战斗域花的是全局灵力，见
## [code]combat_bag_use.gd[/code] 的注记），故属性行只写实际存在的那三项。[br]
## [br][b]加成走同一次汇总[/b]：角色那一行取 [code]CombatRosterState.get_equipped_bonus[/code]
## （战斗读数值处用的同一个方法），槽位那一行取
## [code]BindingBonusSummary.summarize_binding[/code]——卡面数字与打出来的数字不会分叉。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：依赖全经 [method setup] 注入，每次现读；
## 本类不缓存任何角色 / 卡 / 绑定数据。[br]
##
## @experimental
## 来源: design/ux/combat-ui.md §悬浮详情面板、design/gdd/combat-ui-system.md §手牌区、
## GDD binding-system.md §1、ADR-0031 §2。

## 文案纯函数（内容与措辞的唯一来源）。
const TextScript: GDScript = preload("res://src/ui/combat/shared/combat_tooltip_text.gd")
## 装佩结算适配层（槽位三元组 → 绑定 ID / 卡名）。
const EquipBridgeScript: GDScript = preload(
		"res://src/feature/inventory/combat_equip_bridge.gd")
## 单条绑定的加成汇总（与角色整卡的汇总同一段内部实现——各算一遍必然分叉）。
const BonusSummaryScript: GDScript = preload(
		"res://src/feature/binding/binding_bonus_summary.gd")

## 战场门面（需实现 [code]actor_card[/code] / [code]hand_snapshot[/code]）。
var _layout: Variant = null
## 战斗系统（HP / 攻击 / 装备加成——可空）。
var _combat: Node = null
## 卡牌系统（手牌与槽位的模板取数——可空）。
var _card_system: Node = null
## 装佩适配层（槽位 → 绑定 ID；可空）。
var _equip: Object = null


## 注入依赖（全部可空——缺失时对应悬停退化为不显示，不抛错）。[br]
## [param p_layout] 战场门面。[param p_combat] 战斗系统（读状态表用）。[br]
## [param p_card_system] 卡牌系统（模板取数）。
func setup(p_layout: Variant, p_combat: Node = null, p_card_system: Node = null) -> void:
	_layout = p_layout
	_combat = p_combat
	_card_system = p_card_system


## 注入装佩适配层（槽位取数与装佩手势共用同一份——两处各持一个会让依赖注入两次）。[br]
## [br][b]只留一个引用，不再包一层手势模块[/b]：槽位三元组 → 绑定 ID 的判定
## （[code]binding_at_slot[/code]）就在适配层自己身上，多包一层既不参与手势、
## 又要把同一批依赖注入第二遍（两处各持一份 = 两处各有一套真理）。
func set_equip(p_equip: Object) -> void:
	_equip = p_equip


## 命中结果 → 浮窗行（无命中 / 取不到内容时为空数组）。[br]
## [br][b]优先级与 [code]CombatInputLayer.hit_test[/code] 一致[/b]：槽位 > 角色 > 手牌
## ——槽位画在角色卡[b]里面[/b]，故必须先问它（悬停在那一格上时玩家问的是「这是什么」，
## 不是「这个人是谁」）。
func lines_for(p_hit: Dictionary) -> Array:
	var slot: Variant = p_hit.get("slot", {})
	if slot is Dictionary and not (slot as Dictionary).is_empty():
		return _slot_lines(slot as Dictionary)
	var ally_id: int = int(p_hit.get("ally_id", -1))
	if ally_id >= 0:
		return _character_lines(ally_id)
	var card_id: int = int(p_hit.get("card_id", -1))
	if card_id >= 0:
		return _hand_lines(card_id)
	return []


# ═══════════════════════════════════════════════════════════════════════════════
# ① 槽位格：只讲这一件
# ═══════════════════════════════════════════════════════════════════════════════

## 某一格的浮窗行——名字 + 这一件自己的加成。[br]
## [br][b]空槽不显示[/b]：命中测试本就只认已占的格（[code]binding_slot_at_local[/code]），
## 这里再守一次是防调用方绕过它——空槽的浮窗只会是一句「已装备」的假话。
func _slot_lines(p_slot: Dictionary) -> Array:
	var manager: Node = _autoload(&"BindingManager")
	if manager == null or not manager.has_method(&"get_binding"):
		return []
	var binding_id: int = _binding_at(p_slot)
	if binding_id < 0:
		return []
	var record: Variant = manager.call(&"get_binding", binding_id)
	if record == null:
		return []
	var card_name: String = str(record.get(&"card_name"))
	if card_name.strip_edges().is_empty():
		card_name = _card_name_of_instance(int(record.get(&"card_instance_id")))
	var bonus: Dictionary = _binding_bonus(binding_id)
	return TextScript.slot_lines(card_name, bonus)


## 槽位三元组 → 绑定 ID（复用装佩手势的取数口径——「卡面第 N 格」与「第 N 条绑定」
## 必须是同一件东西，那一段判定只写一处）。
func _binding_at(p_slot: Dictionary) -> int:
	if _equip != null and (_equip as Object).has_method(&"binding_at_slot"):
		return int((_equip as Object).call(&"binding_at_slot",
				int(p_slot.get("character_id", -1)),
				int(p_slot.get("slot_type", -1)),
				int(p_slot.get("slot_index", -1))))
	return -1


## 单条绑定的加成汇总（与整身汇总同一段内部实现）。
func _binding_bonus(p_binding_id: int) -> Dictionary:
	return BonusSummaryScript.for_binding(p_binding_id, _autoload(&"BindingManager"))


## 卡实例 → 模板名（取不到返回空串——调用方落「已装备」占位）。
func _card_name_of_instance(p_card_instance_id: int) -> String:
	var template: Variant = _template_of(p_card_instance_id)
	return str(_field(template, "name", ""))


# ═══════════════════════════════════════════════════════════════════════════════
# ② 角色卡整卡：全部属性 + 汇总加成
# ═══════════════════════════════════════════════════════════════════════════════

## 整卡浮窗行——名字 / 生命 · 攻击 · 防御 / 来自功法法宝的加成 / 其它效果。[br]
## [br][b]攻击与防御取含加成的当前值[/b]（[code]CombatRosterState.get_atk[/code] 一族）
## ——玩家看到的就是结算会用的那个数；加成那行回答「其中多少是装备给的」。[br]
## [br][b]战斗域没有行动力[/b]：那是探索域的度量（[code]action-point-system.md[/code]），
## 战斗里花的是全局灵力、不按角色记，故不凭空编一行出来。
func _character_lines(p_character_id: int) -> Array:
	var roster: RefCounted = _roster_state()
	if roster == null:
		return []
	var hp: Dictionary = _hp_of(p_character_id)
	var atk: int = int(roster.call(&"get_atk", p_character_id))
	var defense: int = int(roster.call(&"get_defense", p_character_id))
	var bonus: Dictionary = roster.call(&"get_equipped_bonus", p_character_id)
	var lines: Array = TextScript.character_lines(_display_name(p_character_id), hp,
			atk, defense, bonus)
	var extra: String = TextScript.extra_line_of(bonus)
	if not extra.is_empty():
		lines.append(extra)
	return lines


## 该角色卡的显示名（从卡节点现读——角色卡是渲染快照的持有者，名就在它身上）。
func _display_name(p_character_id: int) -> String:
	var card: Variant = _actor_card(p_character_id)
	if card == null:
		return ""
	return str((card as Object).get(&"display_name"))


## HP 现读（战斗系统不可用 → 0/0）。
func _hp_of(p_character_id: int) -> Dictionary:
	if _combat == null or not _combat.has_method(&"get_character_hp"):
		return {"current": 0, "max": 0}
	var raw: Variant = _combat.call(&"get_character_hp", p_character_id)
	return raw if raw is Dictionary else {"current": 0, "max": 0}


# ═══════════════════════════════════════════════════════════════════════════════
# ③ 手牌：卡名 · 类型与费用 · 描述 · 每条效果
# ═══════════════════════════════════════════════════════════════════════════════

## 手牌一张卡的浮窗行（快照条目 + 模板——快照提供名字/费用/类型，模板提供描述与效果）。[br]
## [br][b]快照是名字与费用的来源而非模板[/b]：卡面画的就是快照里那几个字段
## （[code]CombatHandSnapshot[/code] 折出来的），浮窗用同一份才不会与卡面写两样。
func _hand_lines(p_card_instance_id: int) -> Array:
	var entry: Dictionary = _hand_entry(p_card_instance_id)
	if entry.is_empty():
		return []
	return TextScript.hand_card_lines(entry, _template_of(p_card_instance_id))


## 手牌快照里那一张（现读——手牌每次变更都重建快照，本地缓存会读到已打出的卡）。
func _hand_entry(p_card_instance_id: int) -> Dictionary:
	if _layout == null or not (_layout as Object).has_method(&"hand_snapshot"):
		return {}
	var raw: Variant = (_layout as Object).call(&"hand_snapshot")
	if not (raw is Array):
		return {}
	for item: Variant in (raw as Array):
		if not (item is Dictionary):
			continue
		var entry: Dictionary = item
		if int(entry.get("card_instance_id", -1)) == p_card_instance_id:
			return entry
	return {}


# ═══════════════════════════════════════════════════════════════════════════════
# 依赖取数
# ═══════════════════════════════════════════════════════════════════════════════

## 战斗状态表（ATK / DEF / 装备加成的唯一读入口所在）。
func _roster_state() -> RefCounted:
	if _combat == null or not _combat.has_method(&"get_roster_state"):
		return null
	return _combat.call(&"get_roster_state") as RefCounted


## 角色卡节点（门面不可用返回 null）。
func _actor_card(p_character_id: int) -> Variant:
	if _layout == null or not (_layout as Object).has_method(&"actor_card"):
		return null
	return (_layout as Object).call(&"actor_card", p_character_id)


## 卡牌模板（卡牌系统不可用 / 实例未知返回 null）。
func _template_of(p_card_instance_id: int) -> Variant:
	if p_card_instance_id < 0 or _card_system == null:
		return null
	if not _card_system.has_method(&"get_template_by_instance_id"):
		return null
	return _card_system.call(&"get_template_by_instance_id", p_card_instance_id)


## 模板字段读取（Object 与 Dictionary 两种承载——同 [code]CombatTooltipText._field[/code]）。
static func _field(p_template: Variant, p_key: String, p_default: Variant) -> Variant:
	if p_template == null:
		return p_default
	var value: Variant = null
	if p_template is Dictionary:
		value = (p_template as Dictionary).get(p_key)
	else:
		value = (p_template as Object).get(p_key)
	return p_default if value == null else value


## Autoload 动态查找（无 SceneTree / 未注册时返回 null，不抛错）。
static func _autoload(p_node_name: StringName) -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(String(p_node_name)))
