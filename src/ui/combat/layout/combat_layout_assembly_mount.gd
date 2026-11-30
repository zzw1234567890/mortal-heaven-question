extends RefCounted
## CombatLayoutAssemblyMount —— 战场角色卡装配台的接线（combat_layout 拆分模块·装配组）。
##
## [b]职责[/b]：实例化 [code]CombatActorStage[/code]（把敌我名册变成战场角色卡并注册进
## 反馈编排器），转发四件事——[method setup]（注入数据源并绑定编排器）、
## [method build_roster] / [method clear_roster]（开战建卡 / 退场清卡）、
## [method play_card] / [method current_caster_id]（UI 出牌入口与施法者查询）、
## [method select_actor] / [method hand_snapshot]（当前操作角色与手牌快照）。[br]
## [b]不持有游戏状态[/b]：名册、HP、ATK 全部经装配台的读取链路现读。
##
## [b]为什么单独成文件[/b]：[code]combat_layout.gd[/code] 是场景挂载侧唯一持有的节点，
## 四组接线此前挤在同一个类里（465 行）。本模块只负责「装配这一组」。
##
## 来源: Sprint 18 / DEBT-CBT-018-1、DEBT-CBT-018-10 第四阶段、
## DEBT-CUI-007-2（combat_layout 拆分）。

## 角色卡装配台脚本（Sprint 18——敌我名册 → 战场角色卡）。
const StageScript: GDScript = preload("res://src/ui/combat/layout/combat_actor_stage.gd")
## 施法者裁定纯函数——[code]NO_CASTER[/code] 哨兵的唯一来源（本模块不裸写 -1）。
const CasterRulesScript: GDScript = preload(
		"res://src/ui/combat/shared/combat_caster_rules.gd")
## 出牌交互闭环控制器（选中 → 目标 → 确认）。
const PlayControllerScript: GDScript = preload(
		"res://src/ui/combat/shared/combat_play_controller.gd")

## 宿主布局根（装配台挂在这里）。
var _layout: Control = null
## 出牌交互闭环控制器（惰性创建——[method play_controller]）。
var _play_controller: RefCounted = null
## 装配台实例（[method build] 创建）。[b]类型为 Variant[/b]：新脚本的全局 class_name
## 依赖导入缓存，鸭子类型调用可避免「首次导入前解析失败」的次序问题。
var stage: Variant = null
## 注入时留存的战斗系统 / 卡牌系统引用。[br]
## [br][b]为什么这里再存一份[/b]：装配台是个 [code]Node[/code]，它的这两个依赖是
## [code]private[/code] 的；而「悬停浮窗该读哪场战斗」必须与「角色卡读的是哪场」
## 是[b]同一个实例[/b]——测试里战斗系统常是独立 new 出来的（不是 Autoload），
## 靠 [code]_autoload(&"CombatSystem")[/code] 会读到另一个（HP 全 0、加成读不出来）。[br]
## [b]不是游戏状态副本[/b]：只是同一个 Node 的引用转发（零状态所有权，ADR-0031 §2）。
var combat_ref: Node = null
var card_system_ref: Node = null


## 构造——传入宿主布局根。
func _init(p_layout: Control) -> void:
	_layout = p_layout


## 构建装配台并落到两侧容器。
## [param p_ally_area] 己方区（前排贴中线）。[param p_enemy_area] 敌方区。
func build(p_ally_area: Control, p_enemy_area: Control) -> void:
	stage = StageScript.new()
	stage.name = "ActorStage"
	_layout.add_child(stage)
	stage.call(&"set_containers", p_ally_area, p_enemy_area)


## 注入数据源并绑定反馈编排器——此后建的卡自动注册（HP 条 / 飘字 / 阵亡淡出才有对象）。
## [br][param p_combat] 战斗系统（信号源 + 名册快照）。[param p_deployment] 部署系统（我方阵位）。[br]
## [param p_card_system] 卡牌系统（角色卡初始 ATK/HP 模板回退 + 手牌快照模板，可空）。[br]
## [param p_binding_manager] 绑定管理器（图标数预留接缝，可空）。[br]
## [param p_coordinator] 反馈编排器（可空——为空时只接线不注册）。
func setup(p_combat: Node, p_deployment: Node, p_card_system: Node = null,
		p_binding_manager: Node = null, p_coordinator: Variant = null) -> void:
	if stage == null:
		return
	# 留存转发用（见 [member combat_ref] 的取舍注记——浮窗要与角色卡读同一场战斗）。
	combat_ref = p_combat
	card_system_ref = p_card_system
	stage.call(&"setup", p_combat, p_deployment, p_card_system, p_binding_manager)
	if p_coordinator != null:
		stage.call(&"bind_coordinator", p_coordinator)


## 本场战斗系统（未注入为 null）——悬停浮窗 / 取数层的依赖来源。
func combat_system() -> Node:
	return combat_ref


## 卡牌系统（未注入为 null）。
func card_system() -> Node:
	return card_system_ref


## 按开战名册构建战场角色卡（开战入口调用）。[br]
## [param p_player_ids] 开战配置里的我方角色 ID（空 → 回退读 DeploymentSystem 阵位）。
func build_roster(p_player_ids: Array = []) -> void:
	if stage == null:
		return
	stage.call(&"build_roster", p_player_ids)


## 清空战场角色卡（战斗结束 / 场景退场——防悬空注册与残留）。
func clear_roster() -> void:
	if stage != null:
		stage.call(&"clear_roster")


## UI 出牌请求——取当前操作角色作施法者后转交 [code]CombatSystem.play_card()[/code]。
func play_card(p_card_instance_id: int, p_target_indices: Array) -> bool:
	if stage == null:
		push_warning("CombatLayout.play_card: 角色卡装配台未装配——出牌中止")
		return false
	return bool(stage.call(&"play_card", p_card_instance_id, p_target_indices))


## 门面转发：带原因的出牌结果（交互层显示提示用）。
func play_card_detailed(p_card_instance_id: int,
		p_target_indices: Array) -> Dictionary:
	if stage == null:
		return {"ok": false, "reason": &"no_combat", "message": "战斗系统未就绪",
			"context": {}}
	return stage.call(&"play_card_detailed", p_card_instance_id, p_target_indices)


## 当前施法者角色 ID（无角色时为 [constant CasterRulesScript.NO_CASTER]）。
## [br][b]为什么本层不裸写 -1[/b]：[code]-1 = 不猜[/code] 是跨三层的同一约定，
## 哨兵只在 [code]combat_caster_rules.gd[/code] 定义一处，这里引用它保持可检索。
func current_caster_id() -> int:
	if stage == null:
		return CasterRulesScript.NO_CASTER
	return int(stage.call(&"current_caster_id"))


## 切换当前操作角色（玩家点选我方角色卡——施法者随之改变）。
func select_actor(p_character_id: int) -> bool:
	if stage == null:
		return false
	return bool(stage.call(&"select_actor", p_character_id))


## 按阵位刷新当前操作角色（阵亡 / 换人后调用）。
func refresh_actors() -> int:
	if stage == null:
		return CasterRulesScript.NO_CASTER
	return int(stage.call(&"refresh_actors"))


## 重读绑定表并写回全部角色卡的功法 / 法宝计数（装佩 / 卸下之后调用）。
## [b]返回[/b]: 刷新的卡数（装配台缺失时为 0）。
func refresh_bindings() -> int:
	if stage == null:
		return 0
	return int(stage.call(&"refresh_bindings"))


## 当前操作角色 ID（交互层高亮用；无角色为 -1）。
func current_actor_id() -> int:
	if stage == null:
		return CasterRulesScript.NO_CASTER
	return int(stage.call(&"current_actor_id"))


## 可切换的我方角色 ID（候选）。
func actor_candidates() -> Array:
	if stage == null:
		return []
	return stage.call(&"actor_candidates")


## 手牌快照（带卡面目标词——手牌区与交互层共用同一份）。
func hand_snapshot() -> Array:
	if stage == null:
		return []
	return stage.call(&"hand_snapshot")


## 命中测试——全局坐标下的敌方角色 ID（无命中 -1）。
func enemy_at(p_global_pos: Vector2) -> int:
	if stage == null:
		return -1
	return int(stage.call(&"enemy_at", p_global_pos))


## 命中测试——全局坐标下的我方角色 ID（无命中 -1）。
func ally_at(p_global_pos: Vector2) -> int:
	if stage == null:
		return -1
	return int(stage.call(&"ally_at", p_global_pos))


## 某角色卡的全局矩形（拖拽落点高亮用；无卡返回空矩形）。
func target_rect(p_character_id: int) -> Rect2:
	if stage == null:
		return Rect2()
	return stage.call(&"target_rect", p_character_id)


## 解析目标列表（不出牌）——UI 高亮 / 选中态合法性查询用。
func resolve_targets(p_explicit: Array) -> Dictionary:
	if stage == null:
		return {"targets": [], "source": 0, "reason": &"unresolved"}
	return stage.call(&"resolve_targets", p_explicit)


## 敌方候选池（顺序即建卡顺序——默认目标与命中测试共用同一份顺序）。
func enemy_candidates() -> Array:
	if stage == null:
		return []
	return stage.call(&"enemy_candidates")


## 当前战斗阶段（战斗系统不可用 → -1）。
func current_phase() -> int:
	if stage == null:
		return -1
	return int(stage.call(&"current_phase"))


## 装配台实例（交互层取手牌 / 目标数据时用；未装配为 null）。
func get_stage() -> Variant:
	return stage


## 出牌交互闭环控制器（选中 → 目标 → 确认 → 反馈）。[br]
## [br][b]惰性创建 + 单例[/b]：UI 的多处手势（拖拽 / 数字键 / 手柄）必须共用同一个
## 控制器——各建一个会让「选中的是哪张」出现多份真理来源。[br]
## [br][b]装配台缺失时返回空的控制器（而非 null）[/b]：交互层不必到处判空；空控制器
## 的 [code]confirm()[/code] 会走「无桥」路径返回拒绝结果，不崩溃。[br]
## [br][b]桥数据源现读[/b]：每次调用都重取——装配台重新 [method setup] 后
## （换战斗系统）控制器不该继续拿着旧桥。
func play_controller() -> RefCounted:
	if _play_controller == null:
		_play_controller = PlayControllerScript.new()
	if stage != null:
		_play_controller.call(&"setup", stage.call(&"get_play_bridge"))
	return _play_controller


## 出牌交互闭环的拒绝结果载体（UI 提示文本的唯一来源）。
func confirm_play() -> Dictionary:
	return play_controller().call(&"confirm")


## 选中一张手牌（走闭环控制器的唯一入口——UI 手势调这个）。
## [b]返回[/b]: 选中后能否确认（非法时不可确认，见 HandSelectionModel）。
func select_hand_card(p_card_instance_id: int, p_affordable: bool = true,
		p_psychic: bool = false) -> bool:
	return bool(play_controller().call(&"select_card", p_card_instance_id,
			p_affordable, p_psychic))
