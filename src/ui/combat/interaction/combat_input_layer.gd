class_name CombatInputLayer
extends Control
## CombatInputLayer —— 战斗出牌的真实输入路径（combat-ui-interaction 001 / 本轮）。
##
## [b]职责[/b]：把鼠标事件变成出牌请求——[br]
##   1. 按下手牌：[code]press[/code] 记卡与位置；[br]
##   2. 移动 ≥8px（[constant CombatDragRules.DRAG_THRESHOLD]）→ 进入拖拽，
##      并起幽灵跟手 + 标出合法落点（[code]CombatDragVisual[/code]）；[br]
##   3. 释放：<8px 视为[b]点击[/b]（点卡 = 选中 / 再点同一张 = 确认；点敌方 = 选目标）；
##      越过阈值视为[b]拖拽[/b]（释放到合法目标 = 出牌；拖到友方而卡不是治友方的 =
##      切换施法者；释放到空白 = 取消）；[br]
##   4. 点我方角色卡 = 切换当前操作角色（施法者）；[br]
##   5. 被拒 → 调 [code]hint_printer[/code] 显示提示（费用不足等）。[br]
## [br][b]装佩 / 卸下那条路不在这里[/b]：拖一张功法 / 法宝松在道友身上、拖一格已装备
## 松在手牌区，都归 [code]CombatEquipGesture[/code]（本层只把命中的槽位与落点交给它）。
## 分开的理由是依赖面不同——绑定那一路要卡牌 / 绑定 / 结算三个系统，出牌这一路不要。[br]
## [br][b]为什么单独成节点[/b]：手势语义归 [code]CombatPlayFlow[/code]（纯类），
## 事件归一与命中测试归这里；[code]CombatLayout[/code] 只负责把它挂上。
## 这样「真实对局里有 InputEvent 驱动出牌」这条边界由本节点单一收口。[br]
## [br][b]输入锁[/b]（ADR-0004）：入口先问 [code]InputManager.is_input_allowed(
## GAMEPLAY, MOUSE)[/code]——阶段 4/5 等动画锁期间不响应（同既有交互契约）。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：不缓存手牌 / HP / 阶段，每次都问门面；
## 按压状态是瞬态交互状态（§2.1 豁免）。[br][b]零轮询[/b]：无 [code]_process()[/code]。
##
## @experimental
## 来源: ADR-0004（路径 C：鼠标走 [code]_gui_input[/code] 并过锁栈）、ADR-0031、
## design/gdd/combat-ui-system.md §手牌交互、combat-ui-interaction story-003。

## 出牌手势语义（点/拖、单/多、确认时机——禁止内联）。
const FlowScript := preload("res://src/ui/combat/shared/combat_play_flow.gd")
## 按压/拖拽状态机（8px 阈值的落点）。
const GestureScript := preload("res://src/ui/combat/interaction/combat_gesture_model.gd")
## 手势数据供给（目标词 / 可负担 / 敌方命中）。
const ProviderScript := preload("res://src/ui/combat/interaction/combat_play_provider.gd")
## 拖拽视觉（幽灵跟手 + 落点高亮——需求 4）。
const DragVisualScript := preload("res://src/ui/combat/interaction/combat_drag_visual.gd")
## 装佩 / 卸下的手势与结算转发（角色槽位 ↔ 手牌区）。
const EquipGestureScript := preload(
		"res://src/ui/combat/interaction/combat_equip_gesture.gd")
## 结果字典工具（判成功 / 取提示文本）。
const PlayResultScript := preload("res://src/feature/combat/combat_play_result.gd")
## 手牌弧形规则（借它算「可用底边」＝底栏上沿，用于底栏避让）。
const ArcRules := preload("res://src/ui/combat/shared/hand_arc_rules.gd")
## 悬停调度（抬手牌 + 收放浮窗——与出牌手势是两件事，故单独成层）。
const HoverScript := preload("res://src/ui/combat/interaction/combat_hover_controller.gd")
## 阶段常量（出牌阶段——手势准入判据）。
const PLAY_PHASE: int = 2

## 非出牌阶段的提示文案（敌方行动 / 攻击结算期间玩家点了手牌时显示）。[br]
## [br][b]为什么写在这里而不是 [code]CombatPlayResult[/code][/b]：那份文案表是
## 「出牌被系统拒绝」的原因映射（费用不足 / 目标非法…），本提示是[b]手势根本没提交[/b]
## 的说明——两者不是同一类事件，混进去会让「出牌结果」表混入非出牌结果。
const NOT_PLAY_PHASE_HINT: String = "当前阶段不能出牌，请等待你的回合"

## 出牌已提交（系统侧成功）——手牌 / 选中态需要刷新。[br]
## [br][b]为什么要有[/b]：0 费卡出牌不触发 [code]cost_changed[/code]，手牌区
## 不会自己重画——玩家会看到已打出的卡还留在手里，再点它只会再次提交同一张卡。
## 刷新由场景接线负责（输入层不持有手牌区）。
signal play_committed

## 手牌 / 角色身上的绑定[b]变了[/b]——手牌区与角色卡都要重画。[br]
## [br][b]为什么与 [signal play_committed] 分开[/b]：装佩与卸下都不出牌，
## 但手牌少一张 / 多一张、卡面多一格 / 少一格，两处画面都得跟上；
## 混用一条信号会让「出牌成功」的提示被装佩路径误发。[br]
## [br][b]为什么[b]没有[/b]「被拒」对应的信号[/b]：被拒时绑定与手牌一字未动，
## 界面上没有任何要刷新的东西——中文原因已由提示条当场显示（[method _hint]），
## 再发一条信号只是让接线层转一圈什么也不做。
signal equip_committed

## 门面（需实现 current_caster_id / select_actor / enemy_at / ally_at /
## hand_snapshot / play_controller 等同形状方法）。
var _layout: Variant = null
## 出牌闭环控制器。
var _controller: RefCounted = null
## 手势语义。
var _flow: RefCounted = null
## 手势数据供给。
var _provider: RefCounted = null
## 按压状态机。
var _gesture: RefCounted = GestureScript.new()
## 拖拽视觉（幽灵 + 落点高亮）。
var _visual: RefCounted = DragVisualScript.new()
## 提示回调——[code]func(message: String) -> void[/code]（空则静默）。
var _hint_printer: Callable = Callable()
## 是否启用（场景未就绪 / 面板打开时可由上层关掉）。
var _enabled: bool = true
## 装佩 / 卸下的手势与结算转发（拖拽那条绑定路走它；本层只做事件归一）。
var _equip_gesture: RefCounted = EquipGestureScript.new()
## 悬停调度层（抬手牌 + 收放浮窗；未接浮窗时仍会抬起手牌卡）。
var _hover: RefCounted = null


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 幽灵要画在整块战场之上——本层是覆盖全屏的节点，挂在自己之下即可（本层
	# 已经被 [code]_place_in_tree[/code] 摆在角色卡与手牌之上）。必须在这里建：
	# [method setup] 里 [code]_layout[/code] 已就绪，但幽灵的父节点是本层自己，
	# 与门面何时注入无关。
	_visual.call(&"attach", self, null, null)
	# 悬停调度同样在这里建（它只要宿主与状态机，门面在 [method setup] 里补）。
	_hover = HoverScript.new(self, null, _gesture)
	# 光标移出本层（顶栏 / 底栏 / 面板之上）时收掉浮窗——那些区域的鼠标事件不再
	# 派发到这里，没有这一手浮窗会停在原位，压住它不该解释的东西。
	mouse_exited.connect(_clear_tooltip)


## 注入门面与提示回调。[br]
## [param p_layout] 战场门面（[code]CombatLayout[/code] 或同形状桩）。[br]
## [param p_hint_printer] 提示打印回调（显示「灵力不足」等文本）。
func setup(p_layout: Variant, p_hint_printer: Callable = Callable()) -> void:
	_layout = p_layout
	_hint_printer = p_hint_printer
	_controller = p_layout.call(&"play_controller")
	_provider = ProviderScript.new()
	_provider.call(&"setup", p_layout, _cost_source())
	_flow = FlowScript.new()
	_flow.call(&"setup", _controller, _provider)
	# 装佩那条路自带两个出口：生效时发 [signal equip_committed]（接线层重画），
	# 中英文案都走同一个提示回调——结算层给的句子原样显示。
	_equip_gesture.call(&"setup", p_layout,
			Callable(self, &"_on_equip_committed"), _hint_printer)
	# 视觉层同样在注入后才认识门面与供给（它要问「这张卡能不能放这儿」「那个人在哪」）。
	_visual.call(&"attach", self, p_layout, _provider)
	# 悬停调度也只是在注入后才知道门面在哪（手牌抬起要问它手牌区）。
	_hover = HoverScript.new(self, p_layout, _gesture)


## 注入悬停浮窗与其取数层（装配侧建好后接上；两者都不注入时悬停仍会抬起手牌卡）。
func set_tooltip(p_tooltip: Variant, p_hover_info: RefCounted = null) -> void:
	if _hover != null:
		_hover.call(&"set_tooltip", p_tooltip, p_hover_info)


## 注入装佩结算适配层（[code]CombatEquipBridge[/code] 或同形状桩）。[br]
## [br][b]为什么单独一口[/b]：它要的是战斗系统 + 卡牌系统 + 绑定系统三件依赖，
## 与 [method setup] 的战场门面不是同一批；生产由交互挂载模块在装配后接上，
## 旧测试桩不接也能跑（功法卡拖到友方退化为切施法者）。[br]
## [br][b]顺手转给数据供给[/b]：拖拽高亮要问「这张卡能不能装」，判据与释放同源
## （[code]CombatPlayFlow.drop[/code] 也问它）。[br]
## [br][b]悬停调度也接这一份[/b]：槽位浮窗要按「第 N 格」反查绑定记录，
## 用的正是同一个适配层（各建一个等于把三件依赖注入两次）。
func set_equip_source(p_equip: Object) -> void:
	_equip_gesture.call(&"set_equip_source", p_equip)
	if _provider != null and (_provider as Object).has_method(&"set_equip_source"):
		(_provider as Object).call(&"set_equip_source", p_equip)
	if _hover != null:
		_hover.call(&"set_equip", p_equip)


## 装佩 / 卸下真的生效了（手势模块的回调出口——转发成本层信号）。
func _on_equip_committed() -> void:
	equip_committed.emit()


## 启用 / 停用输入（模态面板打开时由上层关掉——避免点穿）。
func set_enabled(p_enabled: bool) -> void:
	_enabled = p_enabled
	if not p_enabled:
		_gesture.call(&"cancel")
		_visual.call(&"end")
		_clear_tooltip()


## 收起悬停浮窗（光标离层 / 停用输入）。
func _clear_tooltip() -> void:
	if _hover != null:
		_hover.call(&"clear")


## 悬停调度层实例（测试与截图取证可直接驱动；[code]_init[/code] 后恒非空）。
func get_hover() -> RefCounted:
	return _hover


## 是否启用（测试探针）。
func is_enabled() -> bool:
	return _enabled


## 手势语义实例（测试可直接驱动，不经鼠标事件）。
func get_flow() -> RefCounted:
	return _flow


## 拖拽视觉实例（测试与截图取证直接读它的探针：幽灵文本 / 高亮矩形）。
func get_drag_visual() -> RefCounted:
	return _visual


## 全局坐标 → 命中结果 [code]{card_id, enemy_id, ally_id, slot}[/code]（未命中为 -1）。[br]
## [br][b]优先级[/b]：手牌 > 角色卡上的槽位格 > 我方角色 > 敌方角色——手牌在最上层绘制，
## 玩家点到的就是看到的；槽位格画在角色卡[b]里面[/b]，故必须先问它再问整张卡
## （否则点图标会被当成「点这张卡」而切施法者）。
## [br][b]slot[/b]：命中已占槽位时是 [code]{character_id, slot_type, slot_index}[/code]，
## 否则空字典。
func hit_test(p_global_pos: Vector2) -> Dictionary:
	return {
		"card_id": _card_at(p_global_pos),
		"enemy_id": _enemy_at(p_global_pos),
		"ally_id": _ally_at(p_global_pos),
		"slot": _slot_at(p_global_pos),
	}


# === 输入事件 =================================================================

func _gui_input(event: InputEvent) -> void:
	if not _enabled or _layout == null:
		return
	if event is InputEventMouseButton:
		_handle_button(event)
	elif event is InputEventMouseMotion:
		_handle_motion(event)


## 鼠标按下 / 释放。
func _handle_button(event: InputEventMouseButton) -> void:
	var button: InputEventMouseButton = event
	# 底栏那一条横带不属于本层（「结束出牌 / 退却」在底栏里）。GUI 拾取虽然已由
	# [method _has_point] 让出，但事件仍可能经父级链路落到这里——落到就静默返回，
	# 绝不给「当前阶段不能出牌」的提示：玩家点的是按钮，不是手牌。
	if not _has_point(button.position):
		return
	if button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			if not _input_allowed():
				return
			# 非出牌阶段（阶段 5 敌方行动等）——不接受任何手势，但要给可读提示：
			# 「点了没反应」正是本轮要消灭的失败形态。
			if not _is_play_phase():
				_hint(NOT_PLAY_PHASE_HINT)
				return
			var hit: Dictionary = hit_test(button.global_position)
			var card_id: int = int(hit["card_id"])
			if card_id >= 0:
				_gesture.call(&"press", card_id, button.global_position)
			else:
				# 手牌没命中才轮到角色卡上的槽位格——图标画在卡里，先问它再问整张卡。
				_press_slot(hit.get("slot", {}), button.global_position)
			accept_event()
			return
		_release(button.global_position)
		accept_event()
	elif button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
		# 右键取消（UX #9：右键/ESC 取消当前选择）
		_gesture.call(&"cancel")
		_visual.call(&"end")
		if _flow != null:
			_flow.call(&"cancel")
		accept_event()


## 鼠标移动——刚越过 8px 阈值时起幽灵（需求 4：拖起来要有看得见的反馈），
## 之后每一帧跟手 + 按落点合法性标高亮。[br]
## [br][b]视觉与判定走同一个判据[/b]：高亮问的是
## [code]CombatPlayProvider.is_valid_drop_target[/code]，与释放时 [code]drop[/code]
## 走的是同一个方法——高亮了却不生效（或反之）是把玩家当试错机器。
func _handle_motion(event: InputEventMouseMotion) -> void:
	if bool(_gesture.call(&"is_pressed")):
		if bool(_gesture.call(&"move", event.global_position)):
			_begin_drag_visual(event.global_position)
		if bool(_gesture.call(&"is_dragging")):
			_follow_drag_visual(event.global_position)
		return
	# 没按下时顺带维护悬停态：手牌是叠着排的，悬停卡要抬起来并置顶，
	# 否则被邻居遮住 1/3 的卡永远看不全（老板 2026-11-28 的诉求）；
	# 同时把命中结果交给悬停调度层决定浮窗说什么（那一组是独立的职责）。
	var hit: Dictionary = hit_test(event.global_position)
	if _hover != null:
		_hover.call(&"update", hit, event.global_position)


## 起拖的视觉——来源是手牌还是角色身上的槽位格，两条取数链路不同。
func _begin_drag_visual(p_global_pos: Vector2) -> void:
	if int(_gesture.call(&"pressed_source")) == GestureScript.SOURCE_SLOT:
		var slot: Dictionary = _gesture.call(&"pressed_slot")
		# 箭头起点 = 那一格所在角色卡的中心（「从哪儿拎起来的」）。
		# 拿不到（门面未接 [code]actor_card[/code] / 卡已释放）交给视觉层退成从指针起画。
		_visual.call(&"begin_named",
				_equip_gesture.call(&"slot_label", slot),
				p_global_pos, _actor_card_center(slot))
		return
	_visual.call(&"begin", int(_gesture.call(&"pressed_card_id")), p_global_pos)


## 槽位所属角色卡的中心（全局坐标；拿不到返回 [constant Vector2.INF]）。[br]
## [br][b]为什么问门面要卡节点再取矩形[/b]：角色卡的位置由舞台布局决定，输入层
## 不该自己算一份；[code]actor_card[/code] 是既有门面口（槽位命中测试也走它）。
func _actor_card_center(p_slot: Dictionary) -> Vector2:
	var character_id: int = int(p_slot.get("character_id", -1))
	if character_id < 0 or _layout == null \
			or not _layout.has_method(&"actor_card"):
		return Vector2.INF
	var card: Variant = _layout.call(&"actor_card", character_id)
	if card == null or not is_instance_valid(card) or not (card is Control):
		return Vector2.INF
	return (card as Control).get_global_rect().get_center()


## 拖拽中的视觉——槽位来源跟的是手牌区落点，手牌来源跟的是角色落点。
func _follow_drag_visual(p_global_pos: Vector2) -> void:
	if int(_gesture.call(&"pressed_source")) == GestureScript.SOURCE_SLOT:
		_visual.call(&"follow_slot", p_global_pos)
		return
	_visual.call(&"follow", int(_gesture.call(&"pressed_card_id")), p_global_pos)


## 按下角色卡上的槽位格（无命中时按空白处理——手势照样起，拖动仍可发生）。
## [br][b]分流归 [code]CombatEquipGesture[/code][/b]：`press_slot` 的四个形参与
## 「空槽位怎么算」都是那条绑定路的事，本层只把命中结果递过去。
func _press_slot(p_slot: Variant, p_global_pos: Vector2) -> void:
	_equip_gesture.call(&"press_slot", p_slot, p_global_pos, _gesture)


## 释放——按状态机结果分流为点击或拖拽。[br]
## [br][b]阶段已离开出牌则整体作废[/b]（GDD §边缘情况「拖拽中阶段切换 → 无效释放」）：
## 按压发生在阶段 2、释放时已是敌方行动——这次手势不能生效，否则玩家能在
## 敌方回合里出一张牌。手势状态机与幽灵一并复位，避免残留的按压态污染下一次操作。[br]
## [br][b]落点取「命中角色」而不是「敌方」[/b]：拖到友方身上的分流（治友方的卡选目标 /
## 其余卡切施法者）由 [code]CombatPlayFlow.drop[/code] 判——本层不做这个判定，
## 只把命中的人交上去（判定只此一份）。
func _release(p_global_pos: Vector2) -> void:
	if not _is_play_phase():
		_gesture.call(&"cancel")
		_visual.call(&"end")
		return
	var outcome: Dictionary = _gesture.call(&"release")
	_visual.call(&"end")
	var kind: int = int(outcome.get("kind", GestureScript.KIND_NONE))
	var card_id: int = int(outcome.get("card_id", -1))
	if kind == GestureScript.KIND_NONE:
		return
	# 拖的是角色身上那一格 → 松手只有一个去向：手牌区（卸下）。其余落点都不生效。
	if int(outcome.get("source", GestureScript.SOURCE_NONE)) == GestureScript.SOURCE_SLOT:
		if kind == GestureScript.KIND_DRAG:
			_equip_gesture.call(&"drop_slot", outcome, p_global_pos)
		return
	if kind == GestureScript.KIND_DRAG:
		_act(_flow.call(&"drop", card_id, _target_at(p_global_pos)))
		return
	_action_at(p_global_pos, card_id)


## 松手处的目标角色 ID（敌方优先，其次我方；无命中 -1）。
func _target_at(p_global_pos: Vector2) -> int:
	var enemy_id: int = _enemy_at(p_global_pos)
	if enemy_id >= 0:
		return enemy_id
	return _ally_at(p_global_pos)


## 全局坐标命中的[b]已占槽位格[/b]（[code]{character_id, slot_type, slot_index}[/code]；
## 未命中为空字典）。[br]
## [br][b]几何与文字都归 [code]CombatEquipGesture[/code][/b]——本层只负责「先问我方
## 角色，再把坐标递过去」这一步事件归一。
func _slot_at(p_global_pos: Vector2) -> Dictionary:
	return _equip_gesture.call(&"slot_at", p_global_pos, _ally_at(p_global_pos))


## 点击分流：手牌 > 我方角色 > 敌方目标 > 空白。
func _action_at(p_global_pos: Vector2, p_clicked_card: int) -> void:
	var hit: Dictionary = hit_test(p_global_pos)
	if p_clicked_card >= 0:
		_act(_flow.call(&"click_card", p_clicked_card))
		return
	var ally_id: int = int(hit["ally_id"])
	if ally_id >= 0:
		# 点我方角色 = 切换当前操作角色（出牌施法者随之改变）。
		if bool(_layout.call(&"select_actor", ally_id)):
			_hint("%s 开始行动" % _actor_label(ally_id))
		return
	var enemy_id: int = int(hit["enemy_id"])
	if enemy_id >= 0:
		_act(_flow.call(&"click_target", enemy_id))
		return
	# 空白：取消选中（不出牌、不扣费）。
	_flow.call(&"cancel")


## 执行一次手势结果并处理反馈。
func _act(p_outcome: Dictionary) -> void:
	if p_outcome.is_empty():
		return
	var status: StringName = StringName(str(p_outcome.get("status", &"")))
	var result: Dictionary = p_outcome.get("result", {})
	if status == FlowScript.STATUS_REJECTED:
		_show_rejection(result)
	elif status == FlowScript.STATUS_PLAYED:
		_hint("出牌成功")
		# 手牌已变（卡离手），通知接线层重画——输入层不持有手牌区。
		play_committed.emit()
	elif status == FlowScript.STATUS_ACTOR_PICKED:
		# 拖到友方身上而卡不是治友方的 → 换这个人行动（与点我方角色同一语义）。
		# 真正的切换在本层调门面——手势语义是纯类，不碰节点（见 flow 类文档）。
		_switch_actor(int(result.get("character_id", -1)))
	elif status == FlowScript.STATUS_EQUIP_REQUESTED:
		# 功法 / 法宝拖到自家道友身上 → 装上去（结算与反馈都归装佩手势模块）。
		_equip_gesture.call(&"equip_card",
				int(result.get("card_instance_id", -1)),
				int(result.get("character_id", -1)))


## 切换当前操作角色（拖到友方角色上时走这条；与点击路径同一个出口）。
func _switch_actor(p_character_id: int) -> void:
	if p_character_id < 0 or _layout == null:
		return
	if bool(_layout.call(&"select_actor", p_character_id)):
		_hint("%s 开始行动" % _actor_label(p_character_id))


# === 内部 =====================================================================

## 拒绝 → 显示提示（文案只取 result.message，不自拼）。
func _show_rejection(p_result: Dictionary) -> void:
	var message: String = String(PlayResultScript.message_for(
			StringName(str(p_result.get("reason", &""))),
			p_result.get("context", {})))
	_hint(message)


## 提示回调（未注入 / 空串 → 静默）。
func _hint(p_message: String) -> void:
	if p_message.strip_edges().is_empty() or not _hint_printer.is_valid():
		return
	_hint_printer.call(p_message)


## 输入锁判定（无 InputManager 时放行——桩环境不锁死）。[br]
## [br][b]不再有任何豁免[/b]（DEBT-CBT-018-11 已根治）：战斗系统此前整场持有
## [code]ANIMATION[/code] 锁，为让出牌阶段能收到点击，这里曾开过一条
## 「只剩战斗那把锁 + 阶段 2」的窄口子。现在 [code]CombatSystem[/code] 已把锁
## 收窄到阶段 4/5（进/出配对），严格按锁栈判定即可——豁免连同它的判据
## （[code]_only_battle_animation_lock[/code]）一并删除，少一条需要长期维护的例外。
func _input_allowed() -> bool:
	var im: Node = _autoload(&"InputManager")
	if im == null or not im.has_method(&"is_input_allowed"):
		return true
	return bool(im.call(&"is_input_allowed",
			im.get(&"ActionType").GAMEPLAY, im.get(&"DeviceType").MOUSE))


## 当前是否处于玩家可出牌的阶段（阶段 2）。[br]
## [br][b]与输入锁的分工[/b]：锁管「动画/弹窗期间不许动」，阶段管「这个阶段本来
## 就不是出牌的时候」——敌方行动（阶段 5）即使没有锁也不该接受出牌。[br]
## [br][b]阶段未知（-1）时返回 true[/b]：门面未接线时保持宽松（与
## [code]refresh()[/code] 的「未知即宽松」同口径），否则未接线的调用方会全被拒。
func _is_play_phase() -> bool:
	var phase: int = _current_phase()
	return phase < 0 or phase == PLAY_PHASE


## 当前战斗阶段（门面不可用 → -1）。
func _current_phase() -> int:
	if _layout != null and _layout.has_method(&"current_phase"):
		return int(_layout.call(&"current_phase"))
	return -1


## 费用数据源（CostSystem Autoload——可空）。
func _cost_source() -> Node:
	return _autoload(&"CostSystem")


## 我方角色显示标签（名称管线归叙事层——此处只用 ID 兜底，不臆造名字）。
func _actor_label(p_character_id: int) -> String:
	return "角色 %d" % p_character_id


func _card_at(p_global_pos: Vector2) -> int:
	if _layout == null or not _layout.has_method(&"hand_area"):
		return -1
	var hand: Variant = _layout.call(&"hand_area")
	if hand == null or not (hand as Object).has_method(&"card_instance_id_at"):
		return -1
	return int((hand as Object).call(&"card_instance_id_at", p_global_pos))


func _enemy_at(p_global_pos: Vector2) -> int:
	if _layout != null and _layout.has_method(&"enemy_at"):
		return int(_layout.call(&"enemy_at", p_global_pos))
	return -1


func _ally_at(p_global_pos: Vector2) -> int:
	if _layout != null and _layout.has_method(&"ally_at"):
		return int(_layout.call(&"ally_at", p_global_pos))
	return -1


## Autoload 动态查找（避免测试环境缺 Autoload 时 NameError）。
func _autoload(p_node_name: StringName) -> Node:
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(String(p_node_name)))


## 底栏避让——本层是全屏 [constant MOUSE_FILTER_STOP]，覆盖到哪就吃到哪。
## [br][b]为什么必须让[/b]：「结束出牌 / 退却」按钮在底栏里，被这层盖住后
## 玩家点了没反应（2026-11-28 玩家第二次反馈的正是这个）。GUI 拾取按
## [method _has_point] 判定，返回 false 即穿透给下面的底栏。
## [br]只让出底栏那一条横带，其余（手牌、角色卡、敌人）仍在层内。
func _has_point(p_point: Vector2) -> bool:
	var bar_top: float = _bottom_bar_top()
	if bar_top <= 0.0:
		return true
	return p_point.y < bar_top


## 底栏上沿（内容坐标；无树时返回 0 表示「整层都归我」）。
func _bottom_bar_top() -> float:
	# 用本层自己的高度，不用 [code]get_tree().root.size[/code]——headless 下窗口是
	# 64×64，而战斗宿主是按 1280×720 撑的，取窗口尺寸会把整层都判成「底栏」。
	if size.y <= 0.0:
		return 0.0
	return ArcRules.bottom_limit_y(size.y)
