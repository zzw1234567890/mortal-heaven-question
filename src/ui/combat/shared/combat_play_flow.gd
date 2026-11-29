class_name CombatPlayFlow
extends RefCounted
## CombatPlayFlow —— 出牌手势语义（combat-ui-interaction 001 / 本轮：真实输入路径）。
##
## [b]职责[/b]：把「点卡 / 拖卡 / 点目标 / 点空白」翻译成一次出牌尝试——[br]
##   - [b]点卡[/b]：选中；对同一张卡再点一次即确认（未知词 / 多选 / 自身 / 全体都这样）；[br]
##   - [b]点目标[/b]（已选单体卡）：目标入模并[b]立即确认[/b]（点完就出，GDD 单体）；[br]
##   - [b]点目标[/b]（已选多选卡）：目标累加 / 再点取消，仍等玩家点卡确认；[br]
##   - [b]拖拽释放到目标[/b]：同「点目标」但[b]必定确认[/b]（拖到谁身上就是要打谁）；[br]
##   - [b]拖到友方身上[/b]：卡面冲着友方去的（[code]single_ally[/code] 等）→ 选该目标；
##     其余卡 → 报「切施法者」（与点我方角色同一语义，见 [constant STATUS_ACTOR_PICKED]）；[br]
##   - [b]拖拽释放到空白 / 空白点击[/b]：取消选中，不出牌、不扣费。[br]
## [br][b]与 CombatPlayController 的分工[/b]：控制器管「选中 + 目标 + 确认 + 提示」，
## 本类管[b]手势语义[/b]（点/拖、单/多、确认时机）——手势有多种，判定只此一份。
## [br][b]纯状态[/b]（ADR-0031 Logic 内核模式）：无节点、无输入事件；输入组件的
## [code]_input[/code] 只负责喂坐标与命中结果。因此[b]本类不切施法者[/b]——
## 它只回答「这一下是切施法者」，真正的切换由输入层调门面。
##
## @experimental
## 来源: ADR-0004、ADR-0031、design/gdd/combat-ui-system.md §手牌交互/§出牌目标选择、
## production/epics/combat-ui-interaction/story-003-drag-play-flow.md、
## story-005-target-selection.md。

## 手势处理结果的状态（[method click_card] 等返回值的 [code]status[/code] 键）。
const STATUS_IGNORED: StringName = &"ignored"
const STATUS_SELECTED: StringName = &"selected"
const STATUS_TARGET_PICKED: StringName = &"target_picked"
const STATUS_PLAYED: StringName = &"played"
const STATUS_REJECTED: StringName = &"rejected"
## 手势落在友方角色上、而卡不是冲着友方去的——这一下是[b]切换施法者[/b]。 [br]
## [br][b]为什么由本类报出去而不是静默忽略[/b]：拖着一张火符松在我方道友身上，
## 玩家的意图是「换这个人行动」（与点我方角色同一件事）；静默取消会让这次手势
## 在界面上没有任何后果，正是本轮要消灭的失败形态。[br]
## [br][b]载荷[/b]：[code]result.character_id[/code]——输入层拿它调门面的
## [code]select_actor[/code]（本类不碰节点，见类文档）。[br]
## [b]不确认出牌、不改选中[/b]：卡还拎在手里，选择不被这一下打断。
const STATUS_ACTOR_PICKED: StringName = &"actor_picked"
## 功法 / 法宝拖到我方角色身上——这一下是[b]装佩[/b]，不是出牌。[br]
## [br][b]为什么不在这类里结算[/b]：装佩要走 [code]CharacterEquip[/code] →
## [code]BindingManager[/code] → 手牌的取走，全是节点与 Autoload 的事；本类是纯类
## （见类文档），只报「谁要把哪张装给谁」。[br]
## [br][b]载荷[/b]：[code]{card_instance_id, character_id}[/code]。
const STATUS_EQUIP_REQUESTED: StringName = &"equip_requested"
## 角色卡上的一格拖到了「手牌区」——这一下是[b]卸下[/b]。[br]
## [br][b]为什么与装佩分成两个状态[/b]：两者的载荷完全不同（一个带手牌卡实例 ID、
## 一个带绑定位三元组），合成一个状态会让调用方按「有没有卡 ID」猜分支。
## [br][b]载荷[/b]：[code]{character_id, slot_type, slot_index}[/code]。
const STATUS_UNEQUIP_REQUESTED: StringName = &"unequip_requested"

## 目标策略 / 点选规则 / 结果（全部单一来源，本类不重复常量）。
const Policy := preload("res://src/ui/combat/shared/combat_target_policy.gd")
const Picking := preload("res://src/ui/combat/shared/combat_target_picking.gd")
const PlayResult := preload("res://src/feature/combat/combat_play_result.gd")
const SelectionModel := preload("res://src/ui/combat/shared/hand_selection_model.gd")

## 出牌闭环控制器（[code]CombatPlayController[/code] 或同形状桩）。
var _controller: RefCounted = null
## 数据提供者——需实现 [code]target_type_of / can_afford / is_psychic /
## is_enemy_target / all_enemy_ids[/code]（测试注入桩）。
var _provider: RefCounted = null
## 当前选中卡的目标模式（选中时按卡面词一次性解析）。
var _mode: int = Policy.MODE_ANY
## 当前选中卡的目标词（[method _resolved_targets] 判「全体打哪一边」时要它）。
var _target_type: StringName = &""
## 点选中的目标（多选卡持有；单体卡也经它落到控制器）。
var _picked: Array[int] = []


## 注入依赖。
func setup(p_controller: RefCounted, p_provider: RefCounted) -> void:
	_controller = p_controller
	_provider = p_provider


## 点一张卡：已选中同一张 → 确认出牌；否则选中它。[br]
## [b]返回[/b]: [code]{status, result}[/code]（[code]result[/code] 仅在出牌尝试时存在）。
func click_card(p_card_instance_id: int) -> Dictionary:
	if _controller == null:
		return _rejected(PlayResult.fail(PlayResult.REASON_NO_COMBAT))
	if _controller.call(&"get_selected_card_id") == p_card_instance_id:
		return _confirm()
	if not _select(p_card_instance_id):
		return _result(STATUS_IGNORED)
	# 自身 / 全体卡：目标由系统决定——选中后仍需再点一次（或拖拽）确认，
	# 避免「点一下看介绍」把卡打出去。
	return _result(STATUS_SELECTED)


## 点一个敌方目标（已选卡）。[br]
## [br][b]未选卡 / 非敌方 / 无此目标 → 忽略[/b]（不产生错误提示——玩家可能只是
## 点在了空处）。单体卡点完即确认；多选卡只累加。
func click_target(p_target_id: int) -> Dictionary:
	if _controller == null or _controller.call(&"get_selected_card_id") == SelectionModel.NO_CARD:
		return _result(STATUS_IGNORED)
	if not _is_enemy(p_target_id):
		return _result(STATUS_IGNORED)
	# 自身 / 全体：目标由系统决定——玩家的点选不参与（返回原值而非报错）。[br]
	# 注意这里比的是[b]模式[/b]（不是目标词——[code]needs_player_target[/code] 收的是词）。
	if _mode == Policy.MODE_SELF or _mode == Policy.MODE_AUTO_ALL:
		return _result(STATUS_IGNORED)
	_picked = Picking.apply(_picked, p_target_id, _mode)
	_push_targets()
	if Picking.confirms_immediately(_mode):
		return _confirm()
	return _result(STATUS_TARGET_PICKED)


## 拖拽释放：落在合法目标上 → 记目标并[b]必定确认[/b]；落在友方而卡不是冲着友方
## 去的 → 报「切施法者」；空白处 → 取消选中。[br]
## [br][param p_card_instance_id] 被拖的卡；[param p_target_id] 释放位置命中的角色
## （敌方或我方；-1 = 空白）。[br]
## [br][b]为什么先问落点再问选中[/b]：「这一下打谁」由落点决定，与卡此前是否被选中
## 无关——拖动本身就是明确的目标指定，故落点非法时直接取消而不是保留一个
## 悬着的选中（[code]drop[/code] 会先补选中，见下）。[br]
## [br][b]友方落点的分流[/b]（decision ②）：卡面冲着友方（[code]single_ally[/code] 等）
## → 选该道友为目标；其余卡 → 这一下是「换这个人行动」，与点我方角色同一语义，
## 故报 [constant STATUS_ACTOR_PICKED] 交输入层去调门面的 [code]select_actor[/code]。
func drop(p_card_instance_id: int, p_target_id: int) -> Dictionary:
	if _controller == null:
		return _rejected(PlayResult.fail(PlayResult.REASON_NO_COMBAT))
	# 功法 / 法宝拖到我方角色身上 = 装到该角色身上，[b]不是打出[/b]（不扣费、不进弃牌堆）。
	# 放在友方分流之前：可装佩的卡对「拖到自家道友身上」只有一个解释。
	if p_target_id >= 0 and _is_ally(p_target_id) \
			and _is_equippable(p_card_instance_id):
		return _equip_requested(p_card_instance_id, p_target_id)
	if p_target_id >= 0 and _is_ally(p_target_id) \
			and not _targets_ally(p_card_instance_id):
		return _actor_picked(p_target_id)
	if p_target_id < 0 or not _is_valid_drop(p_card_instance_id, p_target_id):
		cancel()
		return _result(STATUS_IGNORED)
	if not _is_selected(p_card_instance_id) and not _select(p_card_instance_id):
		return _result(STATUS_IGNORED)
	# 拖拽是明确的「打这个目标」——单体/多选都直接确认（多选也不再等第二下点击）。
	_picked = Picking.apply(_picked, p_target_id, _mode)
	_push_targets()
	return _confirm()


## 点空白 / 右键 / ESC：取消选中（幂等）。
func cancel() -> void:
	_picked.clear()
	_mode = Policy.MODE_ANY
	_target_type = &""
	if _controller != null:
		_controller.call(&"cancel")


## 当前选中卡的目标模式（无选中为 [constant Policy.MODE_ANY]）。
func current_mode() -> int:
	return _mode


## 已点选的显式目标（副本）。
func picked_targets() -> Array[int]:
	return _picked.duplicate()


## 出牌闭环控制器引用（UI 落选中视觉 / 手牌自清时需要）。
func get_controller() -> RefCounted:
	return _controller


## 手牌变化后同步选中（卡被移除 → 自清）。[param p_hand_ids] 当前手牌 ID。
func sync_hand(p_hand_ids: Array) -> void:
	if _controller == null:
		return
	if bool(_controller.call(&"sync_hand", p_hand_ids)):
		_picked.clear()
		_mode = Policy.MODE_ANY


# === 内部 =====================================================================

## 选中一张卡（解析其目标模式并清空上一张的目标）。[br]
## [b]返回[/b]: 是否选中成功（控制器永远接受选中——费用不足也可选起来看详情）。
func _select(p_card_instance_id: int) -> bool:
	var target_type: StringName = _target_type_of(p_card_instance_id)
	_controller.call(&"select_card", p_card_instance_id,
			bool(_provider.call(&"can_afford", p_card_instance_id)),
			bool(_provider.call(&"is_psychic")))
	_mode = Policy.mode_of(target_type)
	# 目标词一并留档：全体卡解析自动目标时要靠它分「打敌方 / 打友方」。
	_target_type = target_type
	_picked.clear()
	# 全体卡：目标由系统填满（UI 不需要玩家点）——但仍在玩家确认时才出。
	return true


## 确认出牌（把当前目标写进选中模型后交控制器）。
func _confirm() -> Dictionary:
	_push_targets()
	var result: Dictionary = _controller.call(&"confirm")
	if PlayResult.is_ok(result):
		_picked.clear()
		_mode = Policy.MODE_ANY
		return _played(result)
	return _rejected(result)


## 当前目标列表 → 选中模型。[br]
## 自身 / 全体模式的解析结果：自身为空（治疗落施法者），全体为全部存活敌人。
func _push_targets() -> void:
	if _controller == null:
		return
	_controller.call(&"set_targets", _resolved_targets())


## 按模式解析要交给控制器的显式目标。[br]
## [br][b]全体卡按目标词分边[/b]：冲着友方的（[code]all_ally[/code]）取我方候选，
## 其余取敌方候选——此前一律取敌方，于是「全体友方」的卡会把治疗撒到敌人头上。[br]
## [br][b]提供者缺 [code]all_ally_ids[/code] 时退回空数组[/b]（旧桩 / 未升级的
## 替身）：宁可没有自动目标，也不把友方名单错当成敌方用。
func _resolved_targets() -> Array:
	if _mode == Policy.MODE_SELF:
		return []
	if _mode == Policy.MODE_AUTO_ALL:
		if Policy.targets_ally(_target_type):
			if _provider == null or not (_provider as Object).has_method(&"all_ally_ids"):
				return []
			return _provider.call(&"all_ally_ids")
		return _provider.call(&"all_enemy_ids")
	return _picked


func _target_type_of(p_card_instance_id: int) -> StringName:
	return StringName(str(_provider.call(&"target_type_of", p_card_instance_id)))


## 这张卡是否冲着友方去的（拖到友方身上时用来分流「选目标 / 切施法者」）。[br]
## [br][b]优先问提供者自己的判据[/b]（它手上有词表策略的单一定义处），
## 提供者不提供时才退到「现读目标词 + 本地策略」——两条路算的是同一件事，
## 但桩环境（测试替身）常常只实现前四个方法，退路保证它照样能跑。
func _targets_ally(p_card_instance_id: int) -> bool:
	if _provider != null and (_provider as Object).has_method(&"targets_ally"):
		return bool(_provider.call(&"targets_ally", p_card_instance_id))
	return Policy.targets_ally(_target_type_of(p_card_instance_id))


func _is_enemy(p_target_id: int) -> bool:
	return bool(_provider.call(&"is_enemy_target", p_target_id))


## 落点是否是我方可行动角色（提供者缺判据时为 false——不承诺任何友方落点）。
func _is_ally(p_target_id: int) -> bool:
	if _provider == null or not (_provider as Object).has_method(&"is_ally_target"):
		return false
	return bool(_provider.call(&"is_ally_target", p_target_id))


## 落点对这张卡是否生效（问提供者——「哪张卡能打哪一边」是它的事）。[br]
## [br]缺 [code]is_valid_drop_target[/code] 的桩退到 [method _is_enemy]：
## 旧口径「只有敌方算落点」，行为与改造前一致。
func _is_valid_drop(p_card_instance_id: int, p_target_id: int) -> bool:
	if _provider != null \
			and (_provider as Object).has_method(&"is_valid_drop_target"):
		return bool(_provider.call(&"is_valid_drop_target", p_card_instance_id,
				p_target_id))
	return _is_enemy(p_target_id)


## 这张卡能不能[b]装佩[/b]（功法 / 法宝）。[br]
## [br][b]提供者缺判据时返回 false[/b]（旧桩）：行为与改造前一致——拖到友方身上
## 仍走「切施法者」，不因为一次升级把老替身的行为改掉。
func _is_equippable(p_card_instance_id: int) -> bool:
	if _provider == null \
			or not (_provider as Object).has_method(&"is_equippable_card"):
		return false
	return bool(_provider.call(&"is_equippable_card", p_card_instance_id))


func _is_selected(p_card_instance_id: int) -> bool:
	return _controller != null \
			and int(_controller.call(&"get_selected_card_id")) == p_card_instance_id


func _result(p_status: StringName) -> Dictionary:
	return {"status": p_status, "result": {}}


## 「切施法者」的结果（载荷带角色 ID——输入层拿它调门面，本类不碰节点）。
func _actor_picked(p_character_id: int) -> Dictionary:
	return {"status": STATUS_ACTOR_PICKED, "result": {"character_id": p_character_id}}


## 「装佩」的结果（载荷带卡与目标角色——真正的结算由输入层走适配层）。
func _equip_requested(p_card_instance_id: int, p_character_id: int) -> Dictionary:
	return {"status": STATUS_EQUIP_REQUESTED, "result": {
		"card_instance_id": p_card_instance_id, "character_id": p_character_id,
	}}


func _played(p_result: Dictionary) -> Dictionary:
	return {"status": STATUS_PLAYED, "result": p_result}


func _rejected(p_result: Dictionary) -> Dictionary:
	return {"status": STATUS_REJECTED, "result": p_result}
