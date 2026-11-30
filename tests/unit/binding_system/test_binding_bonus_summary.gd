extends GutTest
## BindingBonusSummary 单元用例（本轮：让已装备的功法 / 法宝真的加成）。[br]
## [br][b]锁定的语义[/b]：[br]
##   ① 零绑定 / 角色 ID 非法 / 绑定表不可用 → [code]{atk: 0, def: 0, extra: {}}[/code]，
##      不抛错；[br]
##   ② 单件法宝的平加成进 [code]atk[/code] / [code]def[/code]；[br]
##   ③ 多件累加（含同名叠层放大）；[br]
##   ④ 模板查不到 → 该来源零贡献（[b]信息不足不猜[/b]）；[br]
##   ⑤ 暂挂绑定不参与（角色离场期加成不该生效）；[br]
##   ⑥ 非平加成（治疗 / 减伤 / 控制…）按类别进 [code]extra[/code]，原值透传。[br]
## [br][b]为什么用真 BindingManager 实例而不是桩[/b]：三索引与叠层记录是汇总的输入，
## 桩造出来的记录形状一旦与真货不同，用例就只在断言自己的假数据。绑定表用
## [code]BM_SCRIPT.new()[/code] 真建，只有[b]卡牌模板[/b]这一头走注入回调——
## 生产走 CardSystem Autoload，而本用例要能直接喂进带防御分量的模板
## （真实 .tres 目前没有该分量，光靠真模板测不出「模板怎么给就怎么取」）。[br]
## [br]来源: ADR-0013 §同名叠加乘法公式、GDD binding-system.md §3/§10、
## 先例 [code]combat_attack_coverage.gd[/code]（信息不足不猜）。

const BRClass := preload("res://src/feature/binding/binding_record.gd")
const BM_SCRIPT := preload("res://src/feature/binding/binding_manager.gd")
const SummaryScript := preload("res://src/feature/binding/binding_bonus_summary.gd")
const EvaluatorScript := preload("res://src/feature/card_effect_engine/card_effect_evaluator.gd")

const GONGFA := 0
const FABAO := 1
## 本命倍率（[code]BindingRecord.native_multiplier[/code] 的 1.0 / 1.5 两档——用例里显式设）。
const NATIVE_MULT: float = 1.5

## 被汇总的角色 ID（用例自己造，不依赖任何 Autoload 数据）。
const CHAR_ID: int = 7001
## 另一名角色——「只算这个人的」那条用它。
const OTHER_CHAR_ID: int = 7002

## 真绑定表实例（三索引与叠层记录的唯一来源）。
var bm: Node = null
## 卡模板夹具——[code]template_id -> 模板字典[/code]（注入给汇总层）。
var templates: Dictionary = {}
## 被汇总层问过的模板 ID 序列（断言「模板缺失不猜」时看它确实问过）。
var asked: Array = []


func before_each() -> void:
	bm = BM_SCRIPT.new()
	# 炼气档 1/1 槽位——用例要装多件，先缓存到化神档（各 3 位）。
	bm.call("cache_slot_limits", GameStateManager.RealmLevel.SPIRIT_TRANSFORMATION)
	# 绑定表默认不挂任何卡牌 / 效果系统存根——本用例只关心「绑定表里有什么」。
	bm.set("card_exists_cb", Callable(self, "_card_exists"))
	templates.clear()
	asked.clear()


func after_each() -> void:
	if bm != null:
		bm.free()
		bm = null
	templates.clear()
	asked.clear()


# ═══════════════════════════════════════════════════════════════════════════════
# ① 零值：没有绑定就没有加成
# ═══════════════════════════════════════════════════════════════════════════════

func test_no_binding_yields_zero() -> void:
	## 一件都没绑 → 三个字段全零、[code]extra[/code] 为空。[br]
	## [br][b]为什么这条排第一[/b]：它是「加成真的是从绑定来的」的反证——
	## 若零绑定就能读出非零，后面所有正数断言都不再有信息量。
	# Arrange
	var summary: RefCounted = _bonus_summary()
	# Act
	var result: Dictionary = summary.call("summarize", CHAR_ID)
	# Assert
	assert_eq(int(result.get("atk", -1)), 0, "无绑定 → atk 0")
	assert_eq(int(result.get("def", -1)), 0, "无绑定 → def 0")
	assert_true((result.get("extra", null) as Dictionary).is_empty(),
			"无绑定 → extra 为空")


func test_invalid_character_id_yields_zero() -> void:
	## 非法角色 ID（-1）→ 零值，且不去查绑定表（不抛错）。[br]
	## [br][b]为什么守卫要在这里[/b]：负 ID 在绑定表里是「查不到」，但调用方
	## （战斗读数值处）拿它当「这个人不在场上」——静默返回零比抛错更符合调用点。
	# Arrange
	var summary: RefCounted = _bonus_summary()
	# Act
	var result: Dictionary = summary.call("summarize", -1)
	# Assert
	assert_eq(int(result.get("atk", -1)), 0, "-1 → atk 0")
	assert_eq(int(result.get("def", -1)), 0, "-1 → def 0")


func test_binding_manager_absent_yields_zero() -> void:
	## 绑定表不可用（未注入 + 环境里也没有该 Autoload）→ 零值不崩。[br]
	## [br][b]为什么显式传一个空引用去测[/b]：生产路径正是「Autoload 还没起来」
	## 的那一瞬（纯单元测试、启动早期）——那时汇总层必须自己退化成零，
	## 而不是把 NameError 抛给调用方。
	# Arrange——父节点给 null 且伪造「查不到 Autoload」：用一个不在树里的实例
	var summary: RefCounted = SummaryScript.new(null)
	summary.set("_parent", null)
	# Act
	var result: Dictionary = summary.call("summarize", CHAR_ID)
	# Assert
	assert_eq(int(result.get("atk", -1)), 0, "绑定表缺失 → atk 0")
	assert_eq(int(result.get("def", -1)), 0, "绑定表缺失 → def 0")


# ═══════════════════════════════════════════════════════════════════════════════
# ② 单件：平加成进 atk / def
# ═══════════════════════════════════════════════════════════════════════════════

func test_single_artifact_flat_bonus_lands_in_atk() -> void:
	## 单件法宝的平加成落在 [code]atk[/code] 上（[code]buff[/code] 的既有口径是 ATK 增量）。[br]
	## [br][b]为什么数值断言到个位[/b]：「加了 3」与「加了 3.0 但显示成 3」是两件事——
	## 取整口径一旦漂移，玩家看到的与打出来的就会差一点。
	# Arrange
	templates[&"artifact_ji_chu_fa_qi"] = _buff_template(3)
	_bind(101, &"artifact_ji_chu_fa_qi", FABAO)
	# Act
	var result: Dictionary = _bonus_summary().call("summarize", CHAR_ID)
	# Assert
	assert_eq(int(result.get("atk", 0)), 3, "基础法器 → 攻击 +3")
	assert_eq(int(result.get("def", 0)), 0, "模板未声明防御分量 → def 不臆造")


func test_artifact_with_def_component_lands_in_def() -> void:
	## 声明了防御分量的模板 → 数值进 [code]def[/code] 而不是 [code]atk[/code]。[br]
	## [br][b]为什么用注入模板而不是真实 .tres[/b]：现有 4 张法宝模板只有单个
	## [code]buff[/code] 值，描述里的「防御 +2」在数据里[b]没有对应分量[/b]
	## （[code]AlchemyRecipes.ARTIFACT_RECIPES[/code] 的 [code]base_def[/code]
	## 没有写进卡实例）——真模板测不出这条路由，故用同形状的注入模板钉住
	## 「模板怎么给，汇总就往哪儿放」。[br]
	## [br][b]防御分量怎么声明[/b]：效果类型里带 def / 防御 的 [code]buff[/code]
	## 变体（[code]buff_def[/code]）；裸 [code]buff[/code] 仍按 ATK 处理（既有口径不变）。
	# Arrange
	templates[&"artifact_with_def"] = _buff_template(2, "buff_def")
	_bind(102, &"artifact_with_def", FABAO)
	# Act
	var result: Dictionary = _bonus_summary().call("summarize", CHAR_ID)
	# Assert
	assert_eq(int(result.get("def", 0)), 2, "防御分量应进 def")
	assert_eq(int(result.get("atk", 0)), 0, "不该顺带也进 atk")


func test_multi_effects_split_into_atk_and_def() -> void:
	## 一张卡同时声明攻击与防御两条 → 各进各的桶（不是全塞进 atk）。[br]
	## [br][b]为什么这条要单独锁[/b]：评估器把 BUFF 类的值统一写在
	## [code]stat_changes["ATK"][/code] 上，若汇总层只看键名就会把防御那一条
	## 也算成攻击——卡面写着「攻 +3 防 +2」，打出来却是攻 +5，最难归因。
	# Arrange
	templates[&"artifact_twin"] = _multi_template([
		["buff", 3],
		["buff_def", 2],
	])
	_bind(103, &"artifact_twin", FABAO)
	# Act
	var result: Dictionary = _bonus_summary().call("summarize", CHAR_ID)
	# Assert
	assert_eq(int(result.get("atk", 0)), 3, "攻击分量 3")
	assert_eq(int(result.get("def", 0)), 2, "防御分量 2")


# ═══════════════════════════════════════════════════════════════════════════════
# ③ 多件累加 / 同名叠层放大
# ═══════════════════════════════════════════════════════════════════════════════

func test_two_artifacts_accumulate() -> void:
	## 两件不同法宝 → 两个平加成相加。[br]
	## [br][b]为什么这条必须有[/b]：只测单件的话，「遍历绑定表」写成「取第一条」
	## 也能全绿——玩家装第二件时才发现没加。
	# Arrange
	templates[&"artifact_a"] = _buff_template(3)
	templates[&"artifact_b"] = _buff_template(4)
	_bind(110, &"artifact_a", FABAO)
	_bind(111, &"artifact_b", FABAO)
	# Act
	var result: Dictionary = _bonus_summary().call("summarize", CHAR_ID)
	# Assert
	assert_eq(int(result.get("atk", 0)), 7, "3 + 4 = 7")


func test_technique_and_artifact_both_count() -> void:
	## 功法与法宝[b]同一个人身上一起算[/b]（两条槽位不分家）。[br]
	## [br][b]为什么两类都要覆盖[/b]：功法的加成与法宝走的是同一张绑定表，
	## 只按法宝那一类筛会漏掉功法——两类在卡模板上是两个 [code]type[/code] 值，
	## 汇总层若顺手过滤类型就漏了。
	# Arrange
	templates[&"tech_x"] = _buff_template(2)
	templates[&"artifact_y"] = _buff_template(5)
	_bind(120, &"tech_x", GONGFA)
	_bind(121, &"artifact_y", FABAO)
	# Act
	var result: Dictionary = _bonus_summary().call("summarize", CHAR_ID)
	# Assert
	assert_eq(int(result.get("atk", 0)), 7, "功法 2 + 法宝 5 = 7")


func test_stacked_same_card_amplifies() -> void:
	## 同名叠层 → 按 [code]stack_multiplier^(stack_count-1)[/code] 放大。[br]
	## [br][b]为什么叠层口径要在这里锁[/b]：叠层系数只有一处实现
	## （[code]BindingStackFactor[/code]），汇总层若自己写成「张数 × 单卡值」，
	## 卡面显示的加成与真正加到 ATK 上的数就会分叉。[br]
	## 用例模板系数 2.0：3 点叠 2 层 → 3 × 2 = 6。
	# Arrange
	templates[&"artifact_stack"] = _buff_template(3, "buff", 2.0)
	_bind(130, &"artifact_stack", FABAO)
	var stacked: Dictionary = bm.call("stack_card", 131, &"artifact_stack", CHAR_ID, 3)
	assert_true(bool(stacked.get("stacked", false)), "前置：同卡叠层应成功")
	# Act
	var result: Dictionary = _bonus_summary().call("summarize", CHAR_ID)
	# Assert
	assert_eq(int(result.get("atk", 0)), 6, "3 点叠 2 层（×2.0）→ 6")


func test_native_multiplier_applies() -> void:
	## 本命倍率（1.5）参与放大——与 [code]get_binding_context[/code] 同一口径。[br]
	## [br][b]为什么本命也要覆盖[/b]：它是绑定系统里唯一一处非线性放大的来源，
	## 漏了它，本命角色的装备就该是「面板显示加了、打出来没那么多」。
	## 用例直接改记录上的 [code]native_multiplier[/code]（绑定时预计算的那个字段）。
	# Arrange
	templates[&"artifact_native"] = _buff_template(4)
	_bind(140, &"artifact_native", FABAO)
	var record: Variant = bm.call("get_binding", 1)
	record.set("is_native", true)
	record.set("native_multiplier", NATIVE_MULT)
	# Act
	var result: Dictionary = _bonus_summary().call("summarize", CHAR_ID)
	# Assert
	assert_eq(int(result.get("atk", 0)), 6, "4 × 1.5 = 6")


func test_other_characters_bindings_do_not_leak() -> void:
	## 只算这个人的——另一个人身上的装备不算进来。[br]
	## [br][b]为什么这条要单独钉[/b]：绑定表是三索引的，取数时若用了
	## 「遍历全部记录」而不是「按角色取 ID」，整个队伍会共享同一份加成。
	# Arrange
	templates[&"artifact_mine"] = _buff_template(3)
	templates[&"artifact_theirs"] = _buff_template(100)
	_bind(150, &"artifact_mine", FABAO, CHAR_ID)
	_bind(151, &"artifact_theirs", FABAO, OTHER_CHAR_ID)
	# Act
	var result: Dictionary = _bonus_summary().call("summarize", CHAR_ID)
	# Assert
	assert_eq(int(result.get("atk", 0)), 3, "只有自己的 3，不该混进别人的 100")


# ═══════════════════════════════════════════════════════════════════════════════
# ④ 模板缺失 / ⑤ 暂挂
# ═══════════════════════════════════════════════════════════════════════════════

func test_missing_template_contributes_nothing() -> void:
	## 模板查不到 → 该来源零贡献，且不崩。[br]
	## [br][b]为什么不是「回退到卡面描述」[/b]：描述是给人读的散文，解析它等于
	## 把一句中文当成数值来源——一旦文案改一个字，加成就会静默变化。
	## 取不到就说取不到（同 [code]combat_attack_coverage.gd[/code] 的口径）。
	# Arrange——刻意不给 templates 注册这个 ID
	_bind(160, &"artifact_ghost", FABAO)
	# Act
	var result: Dictionary = _bonus_summary().call("summarize", CHAR_ID)
	# Assert
	assert_eq(int(result.get("atk", 0)), 0, "模板缺失 → 零贡献")
	assert_true(asked.has(&"artifact_ghost"), "应确实去问过模板（不是提前放弃）")


func test_suspended_binding_contributes_nothing() -> void:
	## 暂挂中的绑定不生效（角色离场期）——与减伤路径同一条参与条件。[br]
	## [br][b]为什么这条也要测[/b]：暂挂是「人不在场」，加成却照算，
	## 表现是「某人回来后凭空多一截」，而玩家完全无法归因。
	# Arrange
	templates[&"artifact_susp"] = _buff_template(5)
	templates[&"artifact_live"] = _buff_template(2)
	_bind(170, &"artifact_susp", FABAO)
	_bind(171, &"artifact_live", FABAO)
	var suspended: Variant = bm.call("get_binding", 1)
	suspended.set("is_suspended", true)
	# Act
	var result: Dictionary = _bonus_summary().call("summarize", CHAR_ID)
	# Assert
	assert_eq(int(result.get("atk", 0)), 2, "只有未暂挂的 2 点生效")


# ═══════════════════════════════════════════════════════════════════════════════
# ⑥ 非平加成进 extra
# ═══════════════════════════════════════════════════════════════════════════════

func test_heal_effect_lands_in_extra() -> void:
	## 治疗类效果不进 atk / def，按类别进 [code]extra[/code]。[br]
	## [br][b]为什么 extra 的键是类别号而不是中文字符串[/b]：语义解释归显示层
	## （哪里措辞、用什么词是 UI 的事），汇总层只回答「哪一类、多少」——
	## 把中文塞进来会让结算与显示两端都依赖同一套措辞。
	# Arrange
	templates[&"tech_heal"] = _heal_template(1)
	_bind(180, &"tech_heal", GONGFA)
	# Act
	var result: Dictionary = _bonus_summary().call("summarize", CHAR_ID)
	var extra: Dictionary = result.get("extra", {})
	# Assert
	assert_eq(int(result.get("atk", 0)), 0, "治疗不是攻击加成")
	assert_eq(int(extra.get(EvaluatorScript.EffectCategory.HEAL, 0)), 1,
			"治疗量应按类别进 extra")
	assert_false(extra.has(EvaluatorScript.EffectCategory.BUFF),
			"平加成不该同时出现在 extra 里")


func test_reduction_effect_lands_in_extra() -> void:
	## 减伤类效果按自己的类别进 [code]extra[/code]（不是 ATK 增益）。[br]
	## [br][b]为什么与 [code]BindingDamageReduction[/code] 并存不算重复[/b]：
	## 那个模块算的是「受击时乘多少」（含叠层放大与 60% 封顶），
	## 本层回答的是「这个角色身上有哪些类别的效果」——各回答一半，互不替代。
	# Arrange
	templates[&"tech_reduce"] = _reduce_template(15)
	_bind(190, &"tech_reduce", GONGFA)
	# Act
	var result: Dictionary = _bonus_summary().call("summarize", CHAR_ID)
	var extra: Dictionary = result.get("extra", {})
	# Assert
	assert_eq(int(extra.get(EvaluatorScript.EffectCategory.DAMAGE_REDUCE, 0)), 15,
			"减伤百分比应按类别进 extra")
	assert_eq(int(result.get("atk", 0)), 0, "减伤不得写成 ATK 面板增益")


func test_control_effect_lands_in_extra() -> void:
	## 控制类（冰冻 / 混乱 / 禁锢）进 [code]extra[/code]。[br]
	## [br][b]为什么控制也要覆盖[/b]：它是绑定卡里数量最多的一类
	## （霜魄剑诀 / 万魂幡 / 七星困龙阵），漏了它悬停浮窗上就只剩一行卡名。
	# Arrange
	templates[&"tech_freeze"] = _control_template(1)
	_bind(200, &"tech_freeze", GONGFA)
	# Act
	var result: Dictionary = _bonus_summary().call("summarize", CHAR_ID)
	var extra: Dictionary = result.get("extra", {})
	# Assert
	assert_eq(int(extra.get(EvaluatorScript.EffectCategory.CONTROL, 0)), 1,
			"控制强度应按类别进 extra")


func test_unevaluable_effect_is_not_invented_as_a_category() -> void:
	## 未建模的效果类型不进 [code]extra[/code]（不猜成 buff / 其它类）。[br]
	## [br][b]为什么这条重要[/b]：词表外的类型若被归类到一个「看起来差不多」的桶里，
	## 悬停浮窗会印出一行根本没有生效的加成——宁可不显示。
	# Arrange
	templates[&"tech_unknown"] = _buff_template(3, "some_future_effect")
	_bind(210, &"tech_unknown", GONGFA)
	# Act
	var result: Dictionary = _bonus_summary().call("summarize", CHAR_ID)
	# Assert
	assert_eq(int(result.get("atk", 0)), 0, "未知类型不得当成 ATK 增益")
	assert_true((result.get("extra", {}) as Dictionary).is_empty(),
			"未知类型不进 extra")


# ═══════════════════════════════════════════════════════════════════════════════
# 内部：夹具与助手
# ═══════════════════════════════════════════════════════════════════════════════

## 汇总层实例——注入真绑定表 + 模板夹具回调。
func _bonus_summary() -> RefCounted:
	return SummaryScript.new(bm, Callable(self, "_read_template"))


## 模板夹具读取（[method SummaryScript] 的注入点）——记录被问过的 ID。
func _read_template(template_id: Variant) -> Variant:
	var id: StringName = StringName(str(template_id))
	asked.append(id)
	return templates.get(id)


## 绑定一张卡（真走 [code]BindingManager.bind_card[/code]，三索引随之建立）。[br]
## [br][b]返回[/b]: 绑定 ID（失败返回 -1——用例的 [code]assert_true[/code] 会察觉）。
func _bind(p_card_instance_id: int, p_template_id: StringName, p_slot_type: int,
		p_character_id: int = CHAR_ID) -> int:
	var result: Dictionary = bm.call("bind_card", p_card_instance_id, p_template_id,
			p_character_id, p_slot_type)
	assert_true(bool(result.get("success", false)),
			"前置：绑定 %s 应成功（原因：%s）" % [p_template_id, result.get("reason", "?")])
	return int(result.get("binding_id", -1))


## 卡牌实例存在性存根——本用例只考绑定表里的数值，卡本身一律当存在。
func _card_exists(_card_instance_id: int) -> bool:
	return true


## 单条平加成模板。[br]
## [br][param p_attribute_type] 效果类型——[code]buff[/code]（攻）或带 def 的变体（防）。
func _buff_template(p_value: int, p_attribute_type: String = "buff",
		p_stack_multiplier: float = 1.5) -> Dictionary:
	return {
		"card_id": &"fixture", "name": "夹具", "type": 2,
		"effect_type": StringName(p_attribute_type), "effect_value": p_value,
		"stack_multiplier": p_stack_multiplier,
	}


## 多条目模板（[code]effects[/code] 非空 → 以列表为准）。
func _multi_template(p_entries: Array) -> Dictionary:
	var effects: Array = []
	for pair: Array in p_entries:
		var entry := EffectEntry.new()
		entry.effect_type = StringName(str(pair[0]))
		entry.value = int(pair[1])
		effects.append(entry)
	return {
		"card_id": &"fixture_multi", "name": "夹具多效", "type": 2,
		"effects": effects, "stack_multiplier": 1.5,
	}


## 治疗条目模板。
func _heal_template(p_value: int) -> Dictionary:
	return {
		"card_id": &"fixture_heal", "name": "夹具治疗", "type": 1,
		"effect_type": &"heal", "effect_value": p_value, "stack_multiplier": 1.5,
	}


## 减伤条目模板。
func _reduce_template(p_pct: int) -> Dictionary:
	return {
		"card_id": &"fixture_reduce", "name": "夹具减伤", "type": 1,
		"effect_type": &"damage_reduce", "effect_value": p_pct,
		"stack_multiplier": 1.5,
	}


## 控制条目模板。
func _control_template(p_value: int) -> Dictionary:
	return {
		"card_id": &"fixture_control", "name": "夹具控制", "type": 1,
		"effect_type": &"control_freeze", "effect_value": p_value,
		"stack_multiplier": 1.5,
	}
