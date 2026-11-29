extends RefCounted
## CombatEquipGesture —— 战斗里「装佩 / 卸下」的手势落点与结算转发。[br]
## [br][b]职责[/b]：出牌手势里与[b]绑定[/b]有关的那几条分支——[br]
##   · 点角色卡上的槽位格（起拖的坐标来源）；[br]
##   · 拖一张功法 / 法宝松在我方角色身上 → 装上去；[br]
##   · 拖一格已装备松在「手牌区」→ 卸下来；[br]
##   · 落点合法性（手牌区矩形）与槽位几何查询。[br]
## [br][b]为什么从 [code]CombatInputLayer[/code] 拆出来[/b]：它会话只在「拖的是绑定」
## 时才走到，与出牌手势（点 / 拖 / 目标确认）不是同一摊事；混在一个类里会让
## 输入层同时认识卡牌系统、绑定系统、结算层三件依赖。拆开后输入层只管
## 「事件 → 手势 → 出牌请求」，绑定那一路自成一格，两边的失败面也分开了。[br]
## [br][b]结算只有一套[/b]：本模块不判「能不能装」——全部转发
## [code]CombatEquipBridge[/code]（→ [code]character_equip.gd[/code]），
## 连中文文案都逐字来自那里。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：绑定表 / 手牌全部现查，本类不缓存；
## [member _equip] 是适配层句柄，不是游戏状态。[br]
##
## @experimental
## 来源: ADR-0013 §关键接口、ADR-0031 §2、design/ux/interaction-patterns.md
## §装备拖拽（Equip Drag）、GDD binding-system.md §1。

## 手势状态机（取来源常量——本模块只处理 [constant CombatGestureModel.SOURCE_SLOT]）。
const GestureScript := preload("res://src/ui/combat/interaction/combat_gesture_model.gd")

## 松手位置不在手牌区时的提示（可读的失败——静默无反应正是要消灭的形态）。
const HINT_NOT_A_DROP: String = "松手的位置放不下——拖到下方手牌区可卸下"
## 槽位幽灵的兜底文本（绑定记录读不到卡名时——空幽灵与「没在拖」分不出来）。
const LABEL_FALLBACK: String = "已装备"

## 战场门面（需实现 [code]actor_card[/code] / [code]hand_area[/code]）。
var _layout: Variant = null
## 提示回调（[code]func(message: String) -> void[/code]）。
var _hint_printer: Callable = Callable()
## 装佩 / 卸下生效的回调（输入层据此发 [code]equip_committed[/code]）。
var _committed: Callable = Callable()
## 装佩结算适配层（[code]CombatEquipBridge[/code] 或同形状桩；可空）。
var _equip: Object = null


## 注入门面与两个出口回调。[br]
## [br][param p_committed] 装 / 卸真的生效时调（手牌与卡面要重画）；
## 被拒不调——那时绑定与手牌一字未动，没有要刷新的东西。[br]
## [param p_hint_printer] 中文文案的显示端（成功与失败都走它）。
func setup(p_layout: Variant, p_committed: Callable,
		p_hint_printer: Callable) -> void:
	_layout = p_layout
	_committed = p_committed
	_hint_printer = p_hint_printer


## 注入结算适配层（生产由交互挂载模块接上；为空时所有绑定手势静默退化）。[br]
## [br][b]为什么要单独一口[/b]：它要的是战斗系统 + 卡牌系统 + 绑定系统三件依赖，
## 与 [method setup] 的战场门面不是同一批；旧测试桩不接也能跑。
func set_equip_source(p_equip: Object) -> void:
	_equip = p_equip


## 结算适配层可用（测试探针）。
func has_source() -> bool:
	return _equip != null


## 这张卡能不能装佩（问适配层；缺失时为 false——桩环境退化回出牌语义）。
func is_equippable(p_card_instance_id: int) -> bool:
	if _equip == null or not _equip.has_method(&"is_equippable_card"):
		return false
	return bool(_equip.call(&"is_equippable_card", p_card_instance_id))


## 按下角色卡上的槽位格——把命中结果交给手势状态机（无命中按空白处理，
## 拖动仍可发生）。[br]
## [b]返回[/b]: 是否按在了一格[b]已占[/b]的槽位上（调用方据此决定要不要起槽位幽灵）。
func press_slot(p_slot: Variant, p_global_pos: Vector2, p_gesture: RefCounted) -> bool:
	var slot: Dictionary = p_slot if p_slot is Dictionary else {}
	if slot.is_empty():
		p_gesture.call(&"press", -1, p_global_pos)
		return false
	p_gesture.call(&"press_slot", int(slot.get("character_id", -1)),
			int(slot.get("slot_type", -1)), int(slot.get("slot_index", -1)),
			p_global_pos)
	return true


## 松手分流：落在手牌区 → 卸下；落在别处 → 不执行，给一句可读提示。[br]
## [br][b]落点判据与高亮同源[/b]：都是 [code]HandArea.hand_drop_rect[/code]——
## 高亮了却不生效（或反之）是把玩家当试错机器。[br]
## [br][b]槽位三元组从 [param p_outcome] 取，不回问手势层[/b]：释放已经清空按压状态，
## 再去问只会拿到三个 -1——那会让「卸下」永远找不到绑定记录而静默失败。
func drop_slot(p_outcome: Dictionary, p_global_pos: Vector2) -> void:
	var rect: Rect2 = hand_drop_rect()
	if rect.size.x <= 0.0 or not rect.has_point(p_global_pos):
		_hint(HINT_NOT_A_DROP)
		return
	var character_id: int = int(p_outcome.get("character_id", -1))
	var slot_type: int = int(p_outcome.get("slot_type", -1))
	var slot_index: int = int(p_outcome.get("slot_index", -1))
	if _equip == null or not _equip.has_method(&"binding_at_slot") \
			or not _equip.has_method(&"unequip_to_hand"):
		return
	var binding_id: int = int(_equip.call(&"binding_at_slot", character_id,
			slot_type, slot_index))
	if binding_id < 0:
		return
	_apply(_equip.call(&"unequip_to_hand", binding_id))


## 装佩：把手牌里的这张卡装到某位道友身上。[br]
## [br][b]适配层缺失时不假装成功[/b]：直接返回，手势无后果——挂不上线比谎报装了更安全
## （谎报会让卡从手上消失而角色身上什么也没有）。
func equip_card(p_card_instance_id: int, p_character_id: int) -> void:
	if _equip == null or not _equip.has_method(&"equip_from_hand"):
		return
	if p_card_instance_id < 0 or p_character_id < 0:
		return
	_apply(_equip.call(&"equip_from_hand", p_card_instance_id, p_character_id))


## 手牌区落点矩形（全局坐标；拿不到为空矩形 = 不是合法落点）。
func hand_drop_rect() -> Rect2:
	var hand: Variant = _hand()
	if hand == null or not (hand as Object).has_method(&"hand_drop_rect"):
		return Rect2()
	var rect: Variant = (hand as Object).call(&"hand_drop_rect")
	return rect if rect is Rect2 else Rect2()


## 全局坐标命中的[b]已占槽位格[/b]（[code]{character_id, slot_type, slot_index}[/code]；
## 未命中为空字典）。[br]
## [br][param p_ally_id] 该点命中的我方角色（< 0 时直接返回空——没有卡就没有格）。[br]
## [br][b]为什么先问角色卡再问卡本身[/b]：图标画在卡里，坐标也落在卡内——
## 卡自己回答「这个点在不在我某一格上」比在外面重算几何可靠（几何与绘制同源）。
func slot_at(p_global_pos: Vector2, p_ally_id: int) -> Dictionary:
	if p_ally_id < 0 or _layout == null \
			or not (_layout as Object).has_method(&"actor_card"):
		return {}
	var card: Variant = (_layout as Object).call(&"actor_card", p_ally_id)
	if card == null or not (card as Object).has_method(&"binding_slot_at_local"):
		return {}
	var local: Vector2 = (card as Control).get_global_transform_with_canvas() \
			.affine_inverse() * p_global_pos
	var hit: Variant = (card as Object).call(&"binding_slot_at_local", local)
	if not (hit is Dictionary) or (hit as Dictionary).is_empty():
		return {}
	var slot: Dictionary = (hit as Dictionary).duplicate()
	slot["character_id"] = p_ally_id
	return slot


## 槽位格的幽灵文字（卡名；取不到退成「已装备」，不臆造名字）。[br]
## [br][b]两级取名[/b]：先读绑定记录的 [code]card_name[/code]，为空时再按记录的卡实例
## 反查模板名——绑定系统自己不查模板（[code]binding_serializer[/code] 头注释说明
## 那两字段保持默认空值），只认第一级的话幽灵永远写着「已装备」，
## 玩家分不清拎着的是哪一件。[br]
## [br][b]为什么不用卡面图标名[/b]：那一格上绑的是哪一件只有绑定记录知道
## （图标只是张图，同类的卡共用一个图标）。
func slot_label(p_slot: Variant) -> String:
	var slot: Dictionary = p_slot if p_slot is Dictionary else {}
	if _equip == null or not _equip.has_method(&"binding_at_slot"):
		return LABEL_FALLBACK
	var binding_id: int = int(_equip.call(&"binding_at_slot",
			int(slot.get("character_id", -1)), int(slot.get("slot_type", -1)),
			int(slot.get("slot_index", -1))))
	if binding_id < 0:
		return LABEL_FALLBACK
	var manager: Node = _autoload(&"BindingManager")
	if manager == null or not manager.has_method(&"get_binding"):
		return LABEL_FALLBACK
	var record: Variant = manager.call(&"get_binding", binding_id)
	if record == null:
		return LABEL_FALLBACK
	var card_name: String = str(record.get(&"card_name"))
	if not card_name.strip_edges().is_empty():
		return card_name
	if _equip.has_method(&"card_name_of"):
		card_name = str(_equip.call(&"card_name_of",
				int(record.get(&"card_instance_id"))))
	return card_name if not card_name.strip_edges().is_empty() else LABEL_FALLBACK


# === 内部 =====================================================================

## 结算结果 → 界面反馈（成功发一次「绑定变了」，失败只给中文原因）。[br]
## [br][b]文案逐字来自结算层[/b]（[code]character_equip[/code] 的句子），本模块不改写。[br]
## [br][b]装与卸走同一条反馈[/b]：两条路都是「绑定表动了 → 手牌与卡面重画」，
## 差别在适配层内部（一个取走手牌、一个还回手牌），界面不必分两套。
func _apply(p_raw: Variant) -> void:
	var result: Dictionary = p_raw if p_raw is Dictionary else {}
	_hint(str(result.get("message", "")))
	if bool(result.get("ok", false)) and bool(result.get("changed", false)) \
			and _committed.is_valid():
		_committed.call()


## 手牌区句柄（门面缺失 / 未接线时为 null）。
func _hand() -> Variant:
	if _layout == null or not (_layout as Object).has_method(&"hand_area"):
		return null
	return (_layout as Object).call(&"hand_area")


## 提示回调（空串 / 未注入 → 静默）。
func _hint(p_message: String) -> void:
	if p_message.strip_edges().is_empty() or not _hint_printer.is_valid():
		return
	_hint_printer.call(p_message)


## Autoload 动态查找（避免测试环境缺 Autoload 时 NameError）。
static func _autoload(p_node_name: StringName) -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(String(p_node_name)))
