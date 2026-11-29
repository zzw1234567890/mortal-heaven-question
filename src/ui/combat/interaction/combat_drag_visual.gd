class_name CombatDragVisual
extends RefCounted
## CombatDragVisual —— 战斗拖拽的视觉反馈（幽灵跟手 + 合法落点高亮）。[br]
## [br][b]需求 4 的落点[/b]：拖拽期间必须有可识别的反馈——「手里拎着哪张卡」
## （幽灵跟手）与「松手会不会生效」（落点高亮）。两者缺一都会让玩家靠试错才敢松手。[br]
## [br][b]为什么从输入层拆出来[/b]：输入层管「事件 → 手势 → 意图」，本类管「拖到哪、
## 标哪里」——把幽灵的建/收、落点合法性与高亮矩形算在这里，输入层就只剩三行
## （begin / follow / end）；两者的失败面也分开了：手势错是判定错，高亮错是坐标错。[br]
## [br][b]合法性问提供者、矩形问门面[/b]：本类不自己判「这张卡能不能打他」
## （词表策略在 [code]CombatTargetPolicy[/code]、存活判定在候选池），也不自己算
## 角色卡在哪（那是布局的事）——它只把两边接起来画一笔。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2.1 瞬态交互视觉豁免）：不留任何跨手势的数据。[br]
##
## @experimental
## 来源: design/ux/interaction-patterns.md §装备拖拽（Equip Drag）（拖拽反馈的通则）、
## design/gdd/combat-ui-system.md §手牌交互、ADR-0031 §2.1、
## 先例 [code]drag_ghost.gd[/code]（幽灵与高亮的画法单一定义处）。

## 幽灵 + 落点高亮（两个界面共用同一个控件——画法只有一套）。
const GhostScript := preload("res://src/ui/shared/drag_ghost.gd")

## 幽灵上没有卡名时的兜底文本（拿不到名字也不能让幽灵是空的——
## 空幽灵与「没有拖拽」在屏上分不出来）。
const TEXT_UNKNOWN_CARD: String = "卡片 %d"

## 门面（需实现 enemy_at / ally_at / target_rect——本类只鸭子类型调用）。
var _facade: Variant = null
## 手势数据供给（需实现 is_valid_drop_target / card_name_of）。
var _provider: RefCounted = null
## 幽灵控件（挂载时创建）。
var _ghost: Control = null


## 挂载——在 [param p_host] 之下建幽灵（幽灵覆盖整块战场）。[br]
## [br][param p_facade] 战场门面；[param p_provider] 手势数据供给。[br]
## 幂等：重复调用不重建控件。
func attach(p_host: Control, p_facade: Variant, p_provider: RefCounted) -> void:
	if p_host == null:
		return
	_facade = p_facade
	_provider = p_provider
	if _ghost != null and is_instance_valid(_ghost):
		return
	_ghost = GhostScript.new()
	p_host.add_child(_ghost)


## 起拖——显示幽灵并写上卡名（越过 8px 阈值那一刻调一次）。[br]
## [br][param p_global_pos] 当前光标位置（幽灵立刻跟到位，不从原点飞入）。
func begin(p_card_instance_id: int, p_global_pos: Vector2) -> void:
	if _ghost == null or not is_instance_valid(_ghost):
		return
	_ghost.call(&"begin_drag", _card_label(p_card_instance_id), p_global_pos)


## 拖拽中——幽灵跟手，并按落点是否生效决定高亮。[br]
## [br][b]无效落点必须不高亮[/b]：高亮是「松手会生效」的唯一承诺，标了就必须生效
## （[code]drop[/code] 与实际释放走的是同一个判据——[method _drop_target_at]
## 和 [method _valid_drop] 两处都问提供者，不是各写一份）。
func follow(p_card_instance_id: int, p_global_pos: Vector2) -> void:
	if _ghost == null or not is_instance_valid(_ghost):
		return
	_ghost.call(&"move_ghost", p_global_pos)
	var target_id: int = _drop_target_at(p_global_pos)
	_ghost.call(&"set_drop_rect", _target_rect(target_id)
			if _valid_drop(p_card_instance_id, target_id) else GhostScript.NO_RECT)


## 收拖——藏起幽灵并撤掉高亮（幂等：没在拖时调用是安全的空操作）。
func end() -> void:
	if _ghost != null and is_instance_valid(_ghost):
		_ghost.call(&"end_drag")


## 起拖一个[b]非手牌[/b]来源（角色身上的绑定位图标），幽灵写调用方给的文本。[br]
## [br][b]为什么单开一口[/b]：手牌那条路的文本来自卡面快照（[method _card_label]），
## 槽位这条路的文本来自绑定记录——两条取数链路不同，但幽灵控件只有一个。
func begin_named(p_text: String, p_global_pos: Vector2) -> void:
	if _ghost == null or not is_instance_valid(_ghost):
		return
	_ghost.call(&"begin_drag", p_text, p_global_pos)


## 拖拽中（槽位来源）——幽灵跟手 + 手牌区落点高亮。[br]
## [br][b]落点判据与释放同源[/b]：这里问 [method hand_drop_rect]，释放时
## [code]CombatInputLayer._drop_slot[/code] 也问同一个矩形——高亮了却不生效
## （或反之）是把玩家当试错机器。
func follow_slot(p_global_pos: Vector2) -> void:
	if _ghost == null or not is_instance_valid(_ghost):
		return
	_ghost.call(&"move_ghost", p_global_pos)
	var rect: Rect2 = hand_drop_rect()
	_ghost.call(&"set_drop_rect", rect if rect.has_point(p_global_pos)
			else GhostScript.NO_RECT)


## 手牌区落点矩形（全局坐标；拿不到为空矩形 = 不高亮）。
func hand_drop_rect() -> Rect2:
	if _facade == null or not (_facade as Object).has_method(&"hand_area"):
		return GhostScript.NO_RECT
	var hand: Variant = (_facade as Object).call(&"hand_area")
	if hand == null or not (hand as Object).has_method(&"hand_drop_rect"):
		return GhostScript.NO_RECT
	var rect: Variant = (hand as Object).call(&"hand_drop_rect")
	return rect if rect is Rect2 else GhostScript.NO_RECT


# === 探针（测试与截图取证用——不触及内部控件路径）=============================

## 当前是否有幽灵在显示。
func is_dragging() -> bool:
	if _ghost == null or not is_instance_valid(_ghost):
		return false
	return bool(_ghost.call(&"is_dragging"))


## 幽灵上的文字（断言「拎着的是哪一张」）。
func ghost_text() -> String:
	if _ghost == null or not is_instance_valid(_ghost):
		return ""
	return str(_ghost.call(&"ghost_text"))


## 当前是否有落点高亮。
func has_highlight() -> bool:
	if _ghost == null or not is_instance_valid(_ghost):
		return false
	return bool(_ghost.call(&"has_highlight"))


## 当前高亮矩形（幽灵局部坐标；无高亮为空矩形）。
func highlight_rect() -> Rect2:
	if _ghost == null or not is_instance_valid(_ghost):
		return GhostScript.NO_RECT
	return _ghost.call(&"highlight_rect")


## 幽灵控件（截图取证要把它连到场景上——测试探针）。
func ghost() -> Control:
	return _ghost


# === 内部 =====================================================================

## 松手处的目标角色 ID（敌方优先，其次我方；无命中 -1）。[br]
## [br][b]两侧不会同时命中[/b]：敌我卡分属两个容器，屏幕上也分列两区——
## 顺序只是「先问哪一边」，不构成歧义。
func _drop_target_at(p_global_pos: Vector2) -> int:
	if _facade == null:
		return -1
	var enemy_id: int = -1
	if (_facade as Object).has_method(&"enemy_at"):
		enemy_id = int(_facade.call(&"enemy_at", p_global_pos))
	if enemy_id >= 0:
		return enemy_id
	if (_facade as Object).has_method(&"ally_at"):
		return int(_facade.call(&"ally_at", p_global_pos))
	return -1


## 该落点对这张卡是否生效（问提供者——判据只在那一处）。
func _valid_drop(p_card_instance_id: int, p_target_id: int) -> bool:
	if p_target_id < 0 or _provider == null:
		return false
	if not (_provider as Object).has_method(&"is_valid_drop_target"):
		return false
	return bool(_provider.call(&"is_valid_drop_target", p_card_instance_id,
			p_target_id))


## 落点的全局矩形（门面回答「这张卡在哪」；拿不到返回空矩形 = 不高亮）。
func _target_rect(p_target_id: int) -> Rect2:
	if p_target_id < 0 or _facade == null \
			or not (_facade as Object).has_method(&"target_rect"):
		return GhostScript.NO_RECT
	var rect: Variant = _facade.call(&"target_rect", p_target_id)
	return rect if rect is Rect2 else GhostScript.NO_RECT


## 幽灵上的卡名（拿不到就退成「卡片 N」——空幽灵与「没在拖」分不出来）。
func _card_label(p_card_instance_id: int) -> String:
	var name: String = ""
	if _provider != null and (_provider as Object).has_method(&"card_name_of"):
		name = str(_provider.call(&"card_name_of", p_card_instance_id))
	if name.strip_edges().is_empty():
		return TEXT_UNKNOWN_CARD % p_card_instance_id
	return name
