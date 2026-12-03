class_name CombatDragVisual
extends RefCounted
## CombatDragVisual —— 战斗拖拽的视觉反馈（幽灵跟手 + 落点高亮 + 方向箭头）。[br]
## [br][b]两条需求在同一个落点[/b]：拖拽期间必须回答三件事——「手里拎着哪张卡」
## （幽灵跟手）、「松手会不会生效」（落点高亮）、「这一条拖的是哪儿 → 哪儿」
## （方向箭头）。前两条是需求 4，第三条是本轮（参考《月圆之夜》）。缺任何一条，
## 玩家都只能靠试错才敢松手。[br]
## [br][b]为什么从输入层拆出来[/b]：输入层管「事件 → 手势 → 意图」，本类管「拖到哪、
## 标哪里、画什么」——把幽灵与箭头的建/收、落点合法性与矩形算在这里，输入层就只剩
## 三行（begin / follow / end）；两者的失败面也分开了：手势错是判定错，画错是坐标错。[br]
## [br][b]为什么箭头与幽灵是两个控件[/b]：幽灵同时被背包 / 行囊界面使用（那边的落点
## 是列表行，没有「箭头指过来」这回事）；三档语义是战场专用的，塞进共享控件会让
## 另一处也跟着长出一套用不上的分支。箭头挂在幽灵[b]之后[/b]（同 z 下后加的在上）。[br]
## [br][b]合法性问提供者、矩形问门面[/b]：本类不自己判「这张卡能不能打他」
## （词表策略在 [code]CombatTargetPolicy[/code]、存活判定在候选池），也不自己算
## 角色卡在哪（那是布局的事）——它只把两边接起来画一笔。落点[i]是不是手牌区[/i]
## 同样问手牌区自己（[method hand_drop_rect]——落点与释放判据单一定义处）。[br]
## [br][b]三档语义归 [code]DragArrowRules[/code][/b]：本类只把事实（命中了谁 / 对他生不
## 生效 / 在不在区内）喂进去，不在这里写 if-else——判据会被箭头与落点框两处消费，
## 分头写就会长出「箭头说能放、框说不能」的矛盾。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2.1 瞬态交互视觉豁免）：不留任何跨手势的数据。[br]
##
## @experimental
## 来源: design/ux/interaction-patterns.md §装备拖拽（Equip Drag）（拖拽反馈的通则）、
## design/gdd/combat-ui-system.md §手牌交互、ADR-0031 §2.1、
## 本轮任务书（拖拽箭头提示——参考《月圆之夜》）、
## 先例 [code]drag_ghost.gd[/code]（幽灵与高亮的画法单一定义处）。

## 幽灵 + 落点高亮（两个界面共用同一个控件——画法只有一套）。
const GhostScript := preload("res://src/ui/shared/drag_ghost.gd")
## 方向箭头（战场专用——「这条拖到哪儿有效」的三档表达）。
const ArrowScript := preload("res://src/ui/combat/interaction/combat_drag_arrow.gd")
## 三档语义判据（单一定义处——本类只喂事实，不写分支）。
const ArrowRules := preload("res://src/ui/combat/shared/drag_arrow_rules.gd")

## 幽灵上没有卡名时的兜底文本（拿不到名字也不能让幽灵是空的——
## 空幽灵与「没有拖拽」在屏上分不出来）。
const TEXT_UNKNOWN_CARD: String = "卡片 %d"

## 空矩形哨兵（无高亮 / 无落点框——本类与两个控件共用同一个值）。
## [br][b]为什么与 [code]DragGhost.NO_RECT[/code] 同值而非同一个常量[/b]：一个是
## 共享控件的公开面、一个是战场视觉层的公开面——两处都可能被单独使用，
## 引用对方的常量会让「幽灵可独立使用」这条性质消失。
const NO_RECT: Rect2 = Rect2()

## 门面（需实现 enemy_at / ally_at / target_rect——本类只鸭子类型调用）。
var _facade: Variant = null
## 手势数据供给（需实现 is_valid_drop_target / card_name_of）。
var _provider: RefCounted = null
## 幽灵控件（挂载时创建）。
var _ghost: Control = null
## 方向箭头控件（挂载时创建）。
var _arrow: Control = null


## 挂载——在 [param p_host] 之下建幽灵与箭头（两者都覆盖整块战场）。[br]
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
	# 箭头后加 = 画在幽灵之上（Godot 同 z 下按子节点顺序绘制）。
	_arrow = ArrowScript.new()
	p_host.add_child(_arrow)


## 起拖——显示幽灵与箭头（越过 8px 阈值那一刻调一次）。[br]
## [br][param p_global_pos] 当前光标位置（两者立刻跟到位，不从原点飞入）。[br]
## [br][b]箭头起点 = 被拖那张牌的中心[/b]：不是指针、不是手牌区原点——「从哪儿拎起来
## 的」正是这条箭头要回答的前半句。中心问手牌区（几何真源是
## [code]HandArcRules.hand_card_position[/code]）；拿不到就退成从指针起画。
func begin(p_card_instance_id: int, p_global_pos: Vector2) -> void:
	if _arrow != null and is_instance_valid(_arrow):
		_arrow.call(&"begin", _hand_card_center(p_card_instance_id), p_global_pos)
	if _ghost == null or not is_instance_valid(_ghost):
		return
	_ghost.call(&"begin_drag", _card_label(p_card_instance_id), p_global_pos)


## 拖拽中——幽灵跟手，并按落点是否生效决定高亮与箭头。[br]
## [br][b]无效落点必须不高亮[/b]：高亮是「松手会生效」的唯一承诺，标了就必须生效
## （[code]drop[/code] 与实际释放走的是同一个判据——[method _drop_target_at]
## 和 [method _valid_drop] 两处都问提供者，不是各写一份）。
func follow(p_card_instance_id: int, p_global_pos: Vector2) -> void:
	var target_id: int = _drop_target_at(p_global_pos)
	var valid: bool = _valid_drop(p_card_instance_id, target_id)
	# 箭头三档：命中且生效 = 可放置（粗环）；落在手牌带内 = 合法落点区（细框）；
	# 其余 = 无效（灰箭头 + 小叉）。「命中了角色但不生效」不降级成区——指针压的是
	# 那张卡，底下那条带不是玩家的意图所指。
	var zone_rect: Rect2 = hand_drop_rect()
	var in_zone: bool = target_id < 0 and zone_rect.has_point(p_global_pos)
	var state: int = ArrowRules.state_of(target_id, valid, in_zone)
	# 粗环圈的是那个人（他的卡矩形），细框圈的是那条带（手牌区矩形）——
	# 两者都是「松手会生效」，但承诺的对象不同。
	_follow_arrow(p_global_pos, state,
			_target_rect(target_id) if state == ArrowRules.STATE_VALID_TARGET
			else zone_rect)
	if _ghost == null or not is_instance_valid(_ghost):
		return
	_ghost.call(&"move_ghost", p_global_pos)
	_ghost.call(&"set_drop_rect", _target_rect(target_id) if valid else NO_RECT)


## 收拖——藏起幽灵与箭头（幂等：没在拖时调用是安全的空操作）。
func end() -> void:
	if _ghost != null and is_instance_valid(_ghost):
		_ghost.call(&"end_drag")
	if _arrow != null and is_instance_valid(_arrow):
		_arrow.call(&"end")


## 起拖一个[b]非手牌[/b]来源（角色身上的绑定位图标），幽灵写调用方给的文本。[br]
## [br][b]为什么单开一口[/b]：手牌那条路的文本来自卡面快照（[method _card_label]），
## 槽位这条路的文本来自绑定记录——两条取数链路不同，但幽灵控件只有一个。[br]
## [br][param p_from_global] 箭头起点（那一格所在角色卡的中心；拿不到传
## [constant Vector2.INF]，退成从指针起画）。
func begin_named(p_text: String, p_global_pos: Vector2,
		p_from_global: Vector2 = Vector2.INF) -> void:
	if _arrow != null and is_instance_valid(_arrow):
		_arrow.call(&"begin", p_from_global, p_global_pos)
	if _ghost == null or not is_instance_valid(_ghost):
		return
	_ghost.call(&"begin_drag", p_text, p_global_pos)


## 拖拽中（槽位来源）——幽灵跟手 + 手牌区落点高亮。[br]
## [br][b]落点判据与释放同源[/b]：这里问 [method hand_drop_rect]，释放时
## [code]CombatInputLayer._drop_slot[/code] 也问同一个矩形——高亮了却不生效
## （或反之）是把玩家当试错机器。[br]
## [br][b]槽位来源只有一条合法落点[/b]：手牌区（卸下）。拖到角色卡上不生效
## （那一格已经在人身上了）——故这里不做角色命中，直接判在不在带内。
func follow_slot(p_global_pos: Vector2) -> void:
	var rect: Rect2 = hand_drop_rect()
	var inside: bool = rect.has_point(p_global_pos)
	_follow_arrow(p_global_pos,
			ArrowRules.STATE_VALID_ZONE if inside else ArrowRules.STATE_INVALID,
			rect)
	if _ghost == null or not is_instance_valid(_ghost):
		return
	_ghost.call(&"move_ghost", p_global_pos)
	_ghost.call(&"set_drop_rect", rect if inside else NO_RECT)


## 手牌区落点矩形（全局坐标；拿不到为空矩形 = 不高亮）。
func hand_drop_rect() -> Rect2:
	if _facade == null or not (_facade as Object).has_method(&"hand_area"):
		return NO_RECT
	var hand: Variant = (_facade as Object).call(&"hand_area")
	if hand == null or not (hand as Object).has_method(&"hand_drop_rect"):
		return NO_RECT
	var rect: Variant = (hand as Object).call(&"hand_drop_rect")
	return rect if rect is Rect2 else NO_RECT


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
		return NO_RECT
	return _ghost.call(&"highlight_rect")


## 幽灵控件（截图取证要把它连到场景上——测试探针）。
func ghost() -> Control:
	return _ghost


## 箭头控件（测试与截图取证直接读它的探针——[code]_init[/code] 后恒非空）。
func arrow() -> Control:
	return _arrow


## 当前是否在画方向箭头（未拖拽时为 false——「松手即消失」的判据）。
func arrow_visible() -> bool:
	if _arrow == null or not is_instance_valid(_arrow):
		return false
	return bool(_arrow.call(&"arrow_visible"))


## 箭头当前状态（[code]DragArrowRules.STATE_*[/code]——「三档语义」的判据）。
func arrow_state() -> int:
	if _arrow == null or not is_instance_valid(_arrow):
		return ArrowRules.STATE_HIDDEN
	return int(_arrow.call(&"arrow_state"))


## 箭头起点的全局坐标（断言「起点就是被拖那张牌的中心」）。
func arrow_from() -> Vector2:
	if _arrow == null or not is_instance_valid(_arrow):
		return Vector2.INF
	return _arrow.call(&"arrow_from")


## 箭头当前落点框的全局矩形（无框为 [constant NO_RECT]——断言「圈的是谁」）。
func arrow_rect() -> Rect2:
	if _arrow == null or not is_instance_valid(_arrow):
		return NO_RECT
	return _arrow.call(&"arrow_rect")


# === 内部 =====================================================================

## 把状态与落点框交给箭头（控件缺失 / 已释放时静默——视觉层挂在每帧路径上）。
func _follow_arrow(p_global_pos: Vector2, p_state: int, p_rect_global: Rect2) -> void:
	if _arrow == null or not is_instance_valid(_arrow):
		return
	_arrow.call(&"follow", p_global_pos, p_state, p_rect_global)


## 被拖那张手牌的中心（全局坐标）——问手牌区（几何真源）；
## 拿不到（卡不在手牌里 / 手牌区未接线）返回 [constant Vector2.INF]。
func _hand_card_center(p_card_instance_id: int) -> Vector2:
	if _facade == null or not (_facade as Object).has_method(&"hand_area"):
		return Vector2.INF
	var hand: Variant = (_facade as Object).call(&"hand_area")
	if hand == null or not (hand as Object).has_method(&"card_center_global"):
		return Vector2.INF
	var center: Variant = (hand as Object).call(&"card_center_global",
			p_card_instance_id)
	return center if center is Vector2 else Vector2.INF


## 松手处的目标角色 ID（敌方优先，其次我方；无命中 -1）。[br]
## [br][b]两侧不会同时命中[/b]：敌我卡分属两个容器，屏幕上也分列两区——
## 顺序只是「先问哪一边」，不构成歧义。
func _drop_target_at(p_global_pos: Vector2) -> int:
	if _facade == null:
		return -1
	var enemy_id: int = -1
	if (_facade as Object).has_method(&"enemy_at"):
		enemy_id = int((_facade as Object).call(&"enemy_at", p_global_pos))
	if enemy_id >= 0:
		return enemy_id
	if (_facade as Object).has_method(&"ally_at"):
		return int((_facade as Object).call(&"ally_at", p_global_pos))
	return -1


## 该落点对这张卡是否生效（问提供者——判据只在那一处）。
func _valid_drop(p_card_instance_id: int, p_target_id: int) -> bool:
	if p_target_id < 0 or _provider == null:
		return false
	if not (_provider as Object).has_method(&"is_valid_drop_target"):
		return false
	return bool((_provider as Object).call(&"is_valid_drop_target",
			p_card_instance_id, p_target_id))


## 落点的全局矩形（门面回答「这张卡在哪」；拿不到返回空矩形 = 不画框/不高亮）。
func _target_rect(p_target_id: int) -> Rect2:
	if p_target_id < 0 or _facade == null \
			or not (_facade as Object).has_method(&"target_rect"):
		return NO_RECT
	var rect: Variant = (_facade as Object).call(&"target_rect", p_target_id)
	return rect if rect is Rect2 else NO_RECT


## 幽灵上的卡名（拿不到就退成「卡片 N」——空幽灵与「没在拖」分不出来）。
func _card_label(p_card_instance_id: int) -> String:
	var name: String = ""
	if _provider != null and (_provider as Object).has_method(&"card_name_of"):
		name = str((_provider as Object).call(&"card_name_of", p_card_instance_id))
	if name.strip_edges().is_empty():
		return TEXT_UNKNOWN_CARD % p_card_instance_id
	return name
