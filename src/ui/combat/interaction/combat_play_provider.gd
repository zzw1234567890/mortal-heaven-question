class_name CombatPlayProvider
extends RefCounted
## CombatPlayProvider —— 出牌手势语义的数据供给（combat-ui-interaction 001 / 本轮）。
##
## [b]职责[/b]：为 [code]CombatPlayFlow[/code] 回答五类问题——[br]
##   - 这张卡的目标词是什么（卡面 [code]target_type[/code]，取自手牌快照）；[br]
##   - 这张卡叫什么（拖拽幽灵上的文字）；[br]
##   - 这张卡现在付得起吗（现读 CostSystem + 快照费用）；[br]
##   - 现在是不是灵能预览态（阶段非 PLAY）；[br]
##   - 这个 ID 是不是可投的目标（存活敌方候选池 / 可行动的我方角色）。[br]
## [br][b]为什么独立成类[/b]：手势语义（点/拖、单/多）必须与「数据从哪来」解耦——
## 纯函数只吃值，取数收敛在这里；测试可注入桩（不碰 Autoload）。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：战斗名册、HP、手牌全部经装配台现读；
## 本类不缓存。费用经注入的数据源现读（缺失时按「付得起」——桩环境无费用系统时
## 不应把所有卡都判成不可出）。[br]
## [br][b]零轮询[/b]：无 [code]_process()[/code]。
##
## @experimental
## 来源: ADR-0031、design/gdd/combat-ui-system.md §手牌交互/§出牌目标选择、
## production/epics/combat-ui-interaction/story-003-drag-play-flow.md。

## 阶段常量（CombatPhase.PLAY——同 hand_area 先例）。
const PLAY_PHASE: int = 2

## 目标词策略（「这个落点对这张卡成不成立」的判据单一定义处——本类不另立一份）。
const Policy := preload("res://src/ui/combat/shared/combat_target_policy.gd")

## 装配台（手牌快照 / 敌方候选 / 阶段）。[b]类型宽松（Variant）[/b]：交互挂载模块
## 是 RefCounted 门面，测试也会传桩——鸭子类型调用避免 Node/RefCounted 的类型墙。
var _stage: Variant = null
## 费用数据源（需实现 [code]can_afford(cost)[/code]；可空）。
var _cost_source: Node = null
## 装佩来源（需实现 [code]is_equippable_card(id)[/code]——战斗侧的结算适配层；可空）。
var _equip_source: Object = null


## 注入数据源（全部可空——缺失时对应能力退化为宽松默认，不抛错）。
func setup(p_stage: Variant, p_cost_source: Node = null) -> void:
	_stage = p_stage
	_cost_source = p_cost_source


## 注入装佩来源（[code]CombatEquipBridge[/code] 或同形状桩）。[br]
## [br][b]为什么是单独一口而不是塞进 [method setup][/b]：旧的桩替身只实现
## [code]setup(stage, cost)[/code] 两个形参——多加一个位置参数会让它们全部解析失败。
func set_equip_source(p_source: Object) -> void:
	_equip_source = p_source


## 这张卡能不能[b]装佩[/b]（功法 / 法宝——拖到我方角色身上是「装」而不是「打出」）。[br]
## [br][b]判据不在这里写[/b]：类型 → 槽位的映射归结算层（[code]CharacterEquip.slot_type_of[/code]），
## 本类只转发。来源缺失 → false（桩环境里所有卡照旧走出牌，行为与改造前一致）。
func is_equippable_card(p_card_instance_id: int) -> bool:
	if _equip_source == null or not _equip_source.has_method(&"is_equippable_card"):
		return false
	return bool(_equip_source.call(&"is_equippable_card", p_card_instance_id))


## 卡面目标词（查不到返回空串——按未知词处理，允许自由选目标）。
func target_type_of(p_card_instance_id: int) -> StringName:
	for entry: Variant in _snapshot():
		if entry is Dictionary and int((entry as Dictionary).get("card_instance_id", -1)) \
				== p_card_instance_id:
			return StringName(str((entry as Dictionary).get("target_type", "")))
	return &""


## 卡名（拖拽幽灵上的文字；查不到返回空串——调用方以 ID 兜底显示）。
func card_name_of(p_card_instance_id: int) -> String:
	for entry: Variant in _snapshot():
		if entry is Dictionary and int((entry as Dictionary).get("card_instance_id", -1)) \
				== p_card_instance_id:
			return str((entry as Dictionary).get("name", ""))
	return ""


## 这张卡是不是冲着[b]我方[/b]去的（拖到友方角色身上时，只有它们是「选目标」）。[br]
## [br][b]判据不在这里写[/b]：词表 → 是否友方归 [code]CombatTargetPolicy[/code]
## （它已有同义词收敛表，再写一遍别名迟早对不上）。
func targets_ally(p_card_instance_id: int) -> bool:
	return Policy.targets_ally(target_type_of(p_card_instance_id))


## 当前是否付得起这张卡（快照费用 vs CostSystem 现值）。[br]
## [b]0 费始终可负担[/b]（同 [code]CostSystem.can_afford[/code] 语义）；
## 费用源缺失 → true（桩环境不把卡全判死）。
func can_afford(p_card_instance_id: int) -> bool:
	var cost: int = 0
	for entry: Variant in _snapshot():
		if entry is Dictionary and int((entry as Dictionary).get("card_instance_id", -1)) \
				== p_card_instance_id:
			cost = int((entry as Dictionary).get("cost", 0))
			break
	if cost <= 0:
		return true
	if _cost_source == null or not _cost_source.has_method(&"can_afford"):
		return true
	return bool(_cost_source.call(&"can_afford", cost))


## 是否处于灵能预览态（非 PLAY 阶段——可看不可出）。
func is_psychic() -> bool:
	if _stage == null or not (_stage as Object).has_method(&"current_phase"):
		return false
	return int(_stage.call(&"current_phase")) != PLAY_PHASE


## 是否可打的敌方目标（存活候选池里的 ID）。
func is_enemy_target(p_character_id: int) -> bool:
	if _stage == null or not (_stage as Object).has_method(&"enemy_candidates"):
		return false
	for entry: Variant in _stage.call(&"enemy_candidates"):
		if entry is Dictionary and int((entry as Dictionary).get("character_id", -1)) \
				== p_character_id and bool((entry as Dictionary).get("is_alive", true)):
			return true
	return false


## 是否是[b]可当目标的我方角色[/b]（能行动的角色——阵亡者不在候选里）。[br]
## [br][b]判据取自 [code]actor_candidates[/code][/b]：它已经把「未上场 / 阵亡 / 空位」
## 滤掉了（[code]CombatActorSelection.eligible_ids[/code]），本层不再自己读阵位
## ——另写一份存活判定就会与「当前操作角色」的候选算出不同的名单。[br]
## [br][b]门面缺失时返回 false[/b]：拿不到我方名册就不承诺任何友方落点，
## 拖到友方身上退化为「切换施法者」那条既有路径（不静默吞掉手势）。
func is_ally_target(p_character_id: int) -> bool:
	if _stage == null or not (_stage as Object).has_method(&"actor_candidates"):
		return false
	for raw: Variant in _stage.call(&"actor_candidates"):
		if int(raw) == p_character_id:
			return true
	return false


## 这个落点对这张卡是否[b]会生效[/b]（拖拽高亮与释放判定的唯一入口）。[br]
## [br][b]「生效」的两种形态[/b]（见 [code]CombatPlayFlow.drop[/code]）：[br]
##   · 落在[b]敌方[/b]且卡不是冲着友方去的 → 选中该敌方为目标；[br]
##   · 落在[b]我方[/b] → 冲着友方去的卡选中该道友，其余卡切施法者（同点我方角色）。[br]
## [br][b]不生效的两种[/b]：冲着友方去的卡落到敌人身上（治不到敌人）、落点没有角色。[br]
## [br][b]未选卡也问得通[/b]：拖拽起手时卡通常尚未选中（[code]drop[/code] 会先补选中），
## 故按卡实例 ID 现读卡面词，不看当前选中态。[br]
## [br][b]未知词（空串 / 未收录）不当成友方卡[/b]：与 [code]CombatTargetPolicy[/code]
## 「未知词不锁死」同口径——词表没收录就把落点解释成「给队友加血」是过度解读。
## 未知词的卡落到友方身上走「切施法者」，与改词表之前的点击行为一致。
func is_valid_drop_target(p_card_instance_id: int,
		p_character_id: int) -> bool:
	if p_character_id < 0:
		return false
	if is_enemy_target(p_character_id):
		return not targets_ally(p_card_instance_id)
	return is_ally_target(p_character_id)


## 全部存活敌方 ID（全体卡的自动目标）。
func all_enemy_ids() -> Array:
	var ids: Array = []
	if _stage == null or not (_stage as Object).has_method(&"enemy_candidates"):
		return ids
	for entry: Variant in _stage.call(&"enemy_candidates"):
		if not (entry is Dictionary):
			continue
		if not bool((entry as Dictionary).get("is_alive", true)):
			continue
		var character_id: int = int((entry as Dictionary).get("character_id", -1))
		if character_id >= 0:
			ids.append(character_id)
	return ids


## 全部可行动的我方 ID（[code]all_ally[/code] 类卡的自动目标）。[br]
## [br][b]为什么与敌方那两个方法对称[/b]：[code]all_ally[/code] 的卡此前落到
## 「全体」模式后，自动目标一律取[b]敌方[/b]名单——「全体友方」的卡会把治疗
## 撒到敌人头上。补上这一侧，自动目标才有「打哪一边」的区分。
func all_ally_ids() -> Array:
	var ids: Array = []
	if _stage == null or not (_stage as Object).has_method(&"actor_candidates"):
		return ids
	for raw: Variant in _stage.call(&"actor_candidates"):
		var character_id: int = int(raw)
		if character_id >= 0:
			ids.append(character_id)
	return ids


## 手牌快照（装配台不可用时为空数组）。
func _snapshot() -> Array:
	if _stage == null or not (_stage as Object).has_method(&"hand_snapshot"):
		return []
	var snapshot: Variant = _stage.call(&"hand_snapshot")
	return snapshot if snapshot is Array else []
