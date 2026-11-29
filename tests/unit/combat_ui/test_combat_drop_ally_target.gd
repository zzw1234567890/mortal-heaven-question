extends GutTest
## 拖到友方身上的分流 + 全体卡分边（本轮·需求 3）。[br]
## [br][b]本文件锁定三件事[/b]：[br]
##   1. 冲着友方的卡（[code]single_ally[/code] 等）拖到我方角色 → [b]选该道友为目标[/b]；[br]
##   2. 其余卡拖到我方角色 → [b]切施法者[/b]（[code]STATUS_ACTOR_PICKED[/code]，
##      与点我方角色同一语义，卡不被这一下打断）；[br]
##   3. 全体卡按目标词[b]分边[/b]——[code]all_ally[/code] 取我方候选、
##      其余取敌方候选（此前一律取敌方，「全体友方」的卡会把治疗撒到敌人头上）。[br]
## [br][b]第 3 条为什么也在这里[/b]：它与分流共用同一份判据
## （[code]CombatTargetPolicy.targets_ally[/code]）——分开放会让「分边」与
## 「分流」各自演化，迟早对不上。[br]
## [br][b]「先选中，再点敌人」保留[/b]：改动只新增入口，不删旧路径——文件末尾三条
## 用例专门锁它没被改坏。[br]
## [br]全部使用注入桩——不触碰 Autoload。装置见 [code]test_combat_play_flow.gd[/code]
## （同一组依赖，本文件只把桩换成带友方的版本）。
##
## 来源: 本轮任务书第 3 条、design/gdd/combat-ui-system.md §出牌目标选择、
## design/ux/interaction-patterns.md §装备拖拽（Equip Drag）（拖拽落点语义的通则）。

const Flow := preload("res://src/ui/combat/shared/combat_play_flow.gd")
const Controller := preload("res://src/ui/combat/shared/combat_play_controller.gd")
const Selection := preload("res://src/ui/combat/shared/hand_selection_model.gd")
const PlayResult := preload("res://src/feature/combat/combat_play_result.gd")
const Policy := preload("res://src/ui/combat/shared/combat_target_policy.gd")

const CARD_STRIKE: int = 41     ## single_enemy
const CARD_HEAL: int = 42       ## single_ally
const CARD_MASS_HEAL: int = 43  ## all_ally
const CARD_MASS_HIT: int = 44   ## all_enemy
const ENEMY_A: int = 9001
const ENEMY_B: int = 9002
const ALLY_A: int = 8001
const ALLY_B: int = 8002


## 桩出牌桥——记录调用并返回成功。
class BridgeStub extends RefCounted:
	var calls: Array = []

	func play_card_detailed(card_instance_id: int, targets: Array) -> Dictionary:
		calls.append({"card_instance_id": card_instance_id,
			"targets": targets.duplicate()})
		return PlayResult.ok()

	func resolve_targets(explicit: Array) -> Dictionary:
		return {"targets": explicit.duplicate(), "source": 2, "reason": &"explicit_verified"}


## 桩数据供给——[b]带友方侧[/b]（与 [code]CombatPlayProvider[/code] 同形状）。
class AllyProviderStub extends RefCounted:
	var types: Dictionary = {}
	var enemies: Array = [ENEMY_A, ENEMY_B]
	var allies: Array = [ALLY_A, ALLY_B]
	## 是否暴露友方那几个新方法——false 时走 flow 的退路（旧桩形态）。
	var expose_ally_api: bool = true

	func target_type_of(card_instance_id: int) -> StringName:
		return types.get(card_instance_id, &"")

	func can_afford(_card_instance_id: int) -> bool:
		return true

	func is_psychic() -> bool:
		return false

	func is_enemy_target(character_id: int) -> bool:
		return enemies.has(character_id)

	func all_enemy_ids() -> Array:
		return enemies.duplicate()

	func is_ally_target(character_id: int) -> bool:
		return allies.has(character_id)

	func all_ally_ids() -> Array:
		return allies.duplicate()

	func targets_ally(card_instance_id: int) -> bool:
		return Policy.targets_ally(target_type_of(card_instance_id))

	func is_valid_drop_target(card_instance_id: int, character_id: int) -> bool:
		if character_id < 0:
			return false
		if is_enemy_target(character_id):
			return not targets_ally(card_instance_id)
		return is_ally_target(character_id)


var bridge: BridgeStub = null
var provider: AllyProviderStub = null
var flow: RefCounted = null


func before_each() -> void:
	bridge = BridgeStub.new()
	provider = AllyProviderStub.new()
	provider.types = {
		CARD_STRIKE: &"single_enemy", CARD_HEAL: &"single_ally",
		CARD_MASS_HEAL: &"all_ally", CARD_MASS_HIT: &"all_enemy",
	}
	var controller: RefCounted = Controller.new()
	controller.call(&"setup", bridge, Selection.new())
	flow = Flow.new()
	flow.call(&"setup", controller, provider)


# ═══════════════════════════════════════════════════════════════════════════════
# 1. 冲着友方的卡：拖到我方角色 = 选该道友为目标
# ═══════════════════════════════════════════════════════════════════════════════

func test_ally_card_dropped_on_ally_targets_that_ally() -> void:
	## [b]需求 3 的主路径[/b]：治疗卡拖到我方道友身上 → 出牌，目标正是那位道友。[br]
	## [br][b]未选卡也可直接拖[/b]：拖拽本身就是明确的目标指定，不必先点一下卡
	## （拖起来到松手之间玩家没有第二次确认的机会）。
	# Act
	var out: Dictionary = flow.call(&"drop", CARD_HEAL, ALLY_B)
	# Assert
	assert_eq(out["status"], Flow.STATUS_PLAYED, "拖到友方即出牌")
	assert_eq(bridge.calls.size(), 1, "请求到达桥")
	assert_eq(bridge.calls[0]["card_instance_id"], CARD_HEAL, "出的是拖的那张")
	assert_eq(bridge.calls[0]["targets"], [ALLY_B], "目标是松手处那位道友")


func test_ally_card_dropped_on_the_other_ally_switches_target() -> void:
	## 单体友方卡拖给另一个道友 → 目标是新那位（[b]替换[/b]，不累加）。[br]
	## [br][b]为什么必须替换[/b]：单目标卡选两个目标会让「治谁」含糊，系统侧会结算两次。
	# Act
	flow.call(&"drop", CARD_HEAL, ALLY_A)
	flow.call(&"drop", CARD_HEAL, ALLY_B)
	# Assert
	assert_eq(bridge.calls.size(), 2, "两次独立出牌")
	assert_eq(bridge.calls[0]["targets"], [ALLY_A], "第一次治 A")
	assert_eq(bridge.calls[1]["targets"], [ALLY_B], "第二次只治 B（未累加 A）")


func test_ally_card_dropped_on_enemy_is_refused_and_clears_selection() -> void:
	## 治疗卡拖到敌人身上 → 不生效、不出牌，且[b]选中被清掉[/b]（不是留个悬着的选中）。[br]
	## [br][b]为什么不清选中也不对[/b]：落点非法时玩家的意图已经作废；保留选中会让
	## 下一次点敌人时「顺手」把治疗打出去——一次手滑的后果延迟到下一帧才显现。
	# Arrange
	flow.call(&"click_card", CARD_HEAL)
	# Act
	var out: Dictionary = flow.call(&"drop", CARD_HEAL, ENEMY_A)
	# Assert
	assert_eq(out["status"], Flow.STATUS_IGNORED, "非法落点忽略")
	assert_eq(bridge.calls.size(), 0, "不出牌")
	assert_eq(int(flow.call(&"get_controller").call(&"get_selected_card_id")),
			Selection.NO_CARD, "选中被取消")


# ═══════════════════════════════════════════════════════════════════════════════
# 2. 其余卡：拖到我方角色 = 切施法者
# ═══════════════════════════════════════════════════════════════════════════════

func test_enemy_card_dropped_on_ally_reports_actor_picked() -> void:
	## 火符拖到我方道友身上 → 报「切施法者」并带上那位道友的 ID。[br]
	## [br][b]为什么不静默忽略[/b]：玩家的意图是「换这个人行动」（与点我方角色同一件事），
	## 静默取消会让这次手势在界面上没有任何后果。[br]
	## [br][b]为什么不在这里直接切[/b]：手势语义是纯类，不碰节点——真正的
	## [code]select_actor[/code] 由输入层调门面（见 flow 类文档）。
	# Act
	var out: Dictionary = flow.call(&"drop", CARD_STRIKE, ALLY_A)
	# Assert
	assert_eq(out["status"], Flow.STATUS_ACTOR_PICKED, "报切施法者")
	assert_eq(int((out["result"] as Dictionary)["character_id"]), ALLY_A, "载荷是那位道友")
	assert_eq(bridge.calls.size(), 0, "不出牌")


func test_actor_picked_does_not_disturb_the_held_selection() -> void:
	## 切施法者[b]不打断手里拎着的卡[/b]：换完人还得能继续出这一张。[br]
	## [br][b]为什么锁这条[/b]：「换人」与「放弃出牌」是两件事；把选中一并清掉会让
	## 玩家每次换人都要从头再来一次（先点卡、再点目标）。
	# Arrange
	flow.call(&"click_card", CARD_STRIKE)
	# Act
	flow.call(&"drop", CARD_STRIKE, ALLY_A)
	# Assert
	assert_eq(int(flow.call(&"get_controller").call(&"get_selected_card_id")), CARD_STRIKE,
			"选中仍是那张卡")
	assert_eq(flow.call(&"current_mode"), Policy.MODE_SINGLE, "目标模式也还在")


func test_unknown_target_type_dropped_on_ally_switches_actor() -> void:
	## 目标词未收录（空串）的卡拖到友方 → 走切施法者，[b]不当成「给队友加血」[/b]。[br]
	## [br][b]为什么[/b]：词表没收录就把它解释成友方卡是过度解读——按既有口径
	## 「未知词维持旧行为」，拖到友方身上与点我方角色同义。
	# Arrange
	provider.types[CARD_STRIKE] = &""
	# Act
	var out: Dictionary = flow.call(&"drop", CARD_STRIKE, ALLY_A)
	# Assert
	assert_eq(out["status"], Flow.STATUS_ACTOR_PICKED, "未知词按切施法者处理")
	assert_eq(bridge.calls.size(), 0, "不出牌")


func test_drop_on_non_candidate_ally_is_ignored() -> void:
	## 落在我方[b]但不在可行动候选里[/b]（阵亡 / 未上场）→ 不生效也不切换。[br]
	## [br][b]为什么不是切施法者[/b]：切到一个不能行动的人身上等于让玩家卡住——
	## 候选名单已经把不可行动的滤掉了，这里如实判为无效落点。
	# Arrange
	provider.allies = [ALLY_A]
	# Act
	var out: Dictionary = flow.call(&"drop", CARD_STRIKE, ALLY_B)
	# Assert
	assert_eq(out["status"], Flow.STATUS_IGNORED, "非候选友方忽略")
	assert_eq(bridge.calls.size(), 0, "不出牌")


# ═══════════════════════════════════════════════════════════════════════════════
# 3. 全体卡分边（全友方不再把治疗撒到敌人头上）
# ═══════════════════════════════════════════════════════════════════════════════

func test_all_ally_card_fills_targets_from_the_ally_side() -> void:
	## [code]all_ally[/code] 的卡点两下确认后，目标是我方候选——[b]不是敌方[/b]。[br]
	## [br][b]回归点[/b]：此前全体一律取敌方，于是「全体友方」的卡会把治疗撒到敌人身上，
	## 而界面上看不出任何异常（目标由系统填，玩家没有机会发现）。
	# Arrange
	flow.call(&"click_card", CARD_MASS_HEAL)
	# Act
	var out: Dictionary = flow.call(&"click_card", CARD_MASS_HEAL)
	# Assert
	assert_eq(out["status"], Flow.STATUS_PLAYED, "确认后出牌")
	assert_eq(bridge.calls[0]["targets"], [ALLY_A, ALLY_B], "目标是我方全员")


func test_all_enemy_card_still_fills_targets_from_the_enemy_side() -> void:
	## [code]all_enemy[/code] 的卡照旧取敌方候选（分边不是把两边都换过来）。
	# Arrange
	flow.call(&"click_card", CARD_MASS_HIT)
	# Act
	flow.call(&"click_card", CARD_MASS_HIT)
	# Assert
	assert_eq(bridge.calls[0]["targets"], [ENEMY_A, ENEMY_B], "目标是敌方全员")


func test_all_ally_without_ally_api_yields_no_targets() -> void:
	## 供给桩[b]没有友方名单[/b]时，全体友方卡取空目标——宁可没有自动目标，
	## 也不把友方名单错当成敌方用。[br]
	## [br][b]为什么这条要单独锁[/b]：退路若写成「取不到友方就取敌方」，症状是
	## 治疗打在敌人身上，且只在旧桩/未升级替身的环境里出现——最难发现的那一类。
	# Arrange——换成改造前形态的桩（没有友方侧的三个方法）
	_use_legacy_provider()
	flow.call(&"click_card", CARD_MASS_HEAL)
	# Act
	flow.call(&"click_card", CARD_MASS_HEAL)
	# Assert
	assert_eq(bridge.calls[0]["targets"], [], "拿不到友方名单时不填任何目标")


func test_ally_side_falls_back_when_provider_has_no_ally_api() -> void:
	## 旧桩（无 [code]is_ally_target[/code]）下拖到友方 → 退化为「切施法者」。[br]
	## [br][b]为什么退路选这个而不是「当成合法友方落点」[/b]：拿不到我方名册就不承诺
	## 任何友方落点；而拖到友方身上本来就有一条既有语义（切施法者），退到它不丢手势。
	# Arrange
	_use_legacy_provider()
	# Act
	var out: Dictionary = flow.call(&"drop", CARD_HEAL, ALLY_A)
	# Assert
	assert_eq(out["status"], Flow.STATUS_IGNORED, "旧桩下友方落点不生效（也不是切人）")
	assert_eq(bridge.calls.size(), 0, "不出牌")


## 把 flow 的供给换成「改造前形态」的替身（只有那四个方法）。
## [br][b]为什么要专门换一次[/b]：[method Object.has_method] 看的是[b]实际类型[/b]，
## 在一个方法齐全的桩上把开关关掉是测不到退路的——必须真的换一个少的对象。
func _use_legacy_provider() -> void:
	provider.expose_ally_api = false
	flow.call(&"setup", flow.call(&"get_controller"), _LegacyProvider.new(provider))


## 改造前形态的替身（敌方侧齐全、友方侧一概没有）。
class _LegacyProvider extends RefCounted:
	var _source: AllyProviderStub = null

	func _init(p_source: AllyProviderStub) -> void:
		_source = p_source

	func target_type_of(card_instance_id: int) -> StringName:
		return _source.target_type_of(card_instance_id)

	func can_afford(card_instance_id: int) -> bool:
		return _source.can_afford(card_instance_id)

	func is_psychic() -> bool:
		return false

	func is_enemy_target(character_id: int) -> bool:
		return _source.is_enemy_target(character_id)

	func all_enemy_ids() -> Array:
		return _source.all_enemy_ids()


# ═══════════════════════════════════════════════════════════════════════════════
# 4. 旧路径保留（「先选中，再点敌人」不再是唯一入口，但不能被改坏）
# ═══════════════════════════════════════════════════════════════════════════════

func test_click_path_still_plays_on_enemy() -> void:
	## 先点卡、再点敌人——仍在，且仍是[b]立即确认[/b]（本轮只新增入口，不删旧路径）。
	# Arrange
	flow.call(&"click_card", CARD_STRIKE)
	# Act
	var out: Dictionary = flow.call(&"click_target", ENEMY_B)
	# Assert
	assert_eq(out["status"], Flow.STATUS_PLAYED, "点敌人即出牌")
	assert_eq(bridge.calls[0]["targets"], [ENEMY_B], "打的是点的那个")


func test_click_path_on_ally_is_not_target_selection() -> void:
	## 点我方角色[b]不经过 flow[/b]（它是输入层直接调门面切施法者）——flow 的
	## [code]click_target[/code] 只认敌方，点我方返回忽略。这条把边界钉住：
	## 若哪天有人把「点友方」也塞进 [code]click_target[/code]，友方卡会走错路径。
	# Arrange
	flow.call(&"click_card", CARD_HEAL)
	# Act
	var out: Dictionary = flow.call(&"click_target", ALLY_A)
	# Assert
	assert_eq(out["status"], Flow.STATUS_IGNORED, "点我方不是目标选择")
	assert_eq(bridge.calls.size(), 0, "不出牌")


func test_drop_on_enemy_with_strike_card_unchanged() -> void:
	## 攻击卡拖到敌方——与改造前一致（拖拽即确认）。[br]
	## [br][b]本条防的是「分流写漏了常规情形」[/b]：友方分支加在落点判定之前，
	## 若判据写反（例如把「不是友方卡」写成了「是友方卡」的取反），这条会立刻红。
	# Act
	var out: Dictionary = flow.call(&"drop", CARD_STRIKE, ENEMY_A)
	# Assert
	assert_eq(out["status"], Flow.STATUS_PLAYED, "拖到敌方即出牌")
	assert_eq(bridge.calls[0]["targets"], [ENEMY_A], "打的是那个敌人")
