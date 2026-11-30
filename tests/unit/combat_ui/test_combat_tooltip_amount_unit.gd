extends GutTest
## 悬停浮窗的[b]数值单位[/b]回归（2026-11-30 老板反馈「减伤显示成「减伤 15」会被读成
## 15 [b]点[/b]，实际是 15%」）。[br]
## [br][b]锁定的语义[/b]：[br]
##   ① 百分比类别的数值（减伤）在文案里带 [code]%[/code]，且那个数字与
##      [code]EffectEntry.value[/code] 逐位相同；[br]
##   ② 绝对点数类别的数值（治疗 / 伤害加成）[b]不带[/b] [code]%[/code]
##      —— 单位是两条不同的语义，不能一刀切地全加或全不加；[br]
##   ③ 三条出口（手牌效果行 / 整卡「其它效果」行 / 槽位行）口径一致：同一批类别
##      在三处写同一个数同一单位。[br]
## [br][b]为什么这条值得单独立文件[/b]：评估器把 [code]effect_value[/code] 的语义
## 按类别分家——[code]DAMAGE_REDUCE[/code] 是百分比整数（[code]15[/code] = 15%），
## [code]HEAL_BONUS[/code] / [code]DAMAGE_BONUS[/code] 是绝对点数（[code]3[/code] = 3 点）。
## 同一个数字「15」不加单位就会被照「点」去读——玩家按错的数量级做决策，
## 而屏幕上[b]没有任何东西是错的[/b]（不报错、不缺字段），只是少了一个字符。[br]
## [br][b]为什么断言文案而不是断言常量表[/b]：[code]PERCENT_CATEGORIES[/code] 里有没有
## 那个枚举值，玩家看不见；浮窗上那行字才是他读到的东西。[br]
## [br]来源: 本轮任务书第 2 条（减伤文案）、[code]combat_tooltip_text.gd[/code]
## §PERCENT_CATEGORIES、[code]card_effect_evaluator.gd[/code] §数值口径、
## GDD binding-system.md §1。

const TextScript: GDScript = preload("res://src/ui/combat/shared/combat_tooltip_text.gd")
const EvaluatorScript: GDScript = preload(
		"res://src/feature/card_effect_engine/card_effect_evaluator.gd")
const ComposerScript: GDScript = preload(
		"res://src/feature/card_effect_engine/card_effect_composer.gd")
const EntryScript: GDScript = preload("res://src/core/card_system/effect_entry.gd")

## 真实减伤卡（[code]damage_reduce value = 15[/code]）——文案要对着真资产断一次，
## 只在测试里造字典的话，模板字段名漂移了用例照样绿。
const REDUCE_CARD: StringName = &"huan_hua_mi_zong_bu"
## 该卡声明的基础减伤百分比（[code]value = 15[/code]，本命 20 不在本用例口径内）。
const REDUCE_PCT: int = 15


# ═══════════════════════════════════════════════════════════════════════════════
# ① 百分比类别带 %，且数字与条目声明值一致
# ═══════════════════════════════════════════════════════════════════════════════

func test_damage_reduce_amount_carries_percent_sign() -> void:
	## 减伤类别的数值文本应带 [code]%[/code]。[br]
	# Arrange / Act
	var text: String = TextScript.amount_text(
			EvaluatorScript.EffectCategory.DAMAGE_REDUCE, REDUCE_PCT)
	# Assert
	assert_eq(text, "15%", "减伤 15 应写成「15%」")


func test_effect_line_percent_matches_the_entry_value() -> void:
	## 手牌效果行里那个百分数与条目自己的 [code]value[/code] 一致——
	## 不硬写 15，换一张卡（10%）时本用例给出的是另一个数而不是失败。[br]
	# Arrange
	var entry: Resource = EntryScript.new()
	entry.effect_type = &"damage_reduce"
	entry.value = REDUCE_PCT
	var data: Dictionary = entry.call(&"to_card_data", {})
	# Act
	var text: String = TextScript.effect_line(data)
	# Assert
	assert_true(text.contains("%"), "减伤效果行应带百分号：%s" % text)
	assert_true(text.contains("%d%%" % REDUCE_PCT),
			"效果行里的百分数应与条目 value（%d）一致：%s" % [REDUCE_PCT, text])


func test_extra_line_percent_matches_the_bonus_value() -> void:
	## 整卡「其它效果」行里减伤那一笔带 [code]%[/code]，数值取自汇总给的声明值。[br]
	# Arrange
	var bonus: Dictionary = {
		"atk": 0, "def": 0,
		"extra": {EvaluatorScript.EffectCategory.DAMAGE_REDUCE: REDUCE_PCT},
	}
	# Act
	var text: String = TextScript.extra_line_of(bonus)
	# Assert
	assert_true(text.contains("减伤"), "应写出类别中文名：%s" % text)
	assert_true(text.contains("%d%%" % REDUCE_PCT),
			"其它效果行里的减伤应带百分号且数值一致：%s" % text)


func test_slot_line_percent_matches_the_bonus_value() -> void:
	## 槽位悬停那一行同样带 [code]%[/code]——三条出口里最容易漏的就是这条
	## （它走的是与整卡不同的一段拼装）。[br]
	# Arrange
	var bonus: Dictionary = {
		"atk": 0, "def": 0,
		"extra": {EvaluatorScript.EffectCategory.DAMAGE_REDUCE: REDUCE_PCT},
	}
	# Act
	var lines: Array = TextScript.slot_lines("幻花迷踪步", bonus)
	var text: String = "\n".join(lines.map(func(l: Variant) -> String: return str(l)))
	# Assert
	assert_true(text.contains("幻花迷踪步"), "槽位行应含那一件的名字：%s" % text)
	assert_true(text.contains("%d%%" % REDUCE_PCT),
			"槽位行里的减伤应带百分号且数值一致：%s" % text)


# ═══════════════════════════════════════════════════════════════════════════════
# ② 绝对点数类别[b]不[/b]带 %（单位不能一刀切）
# ═══════════════════════════════════════════════════════════════════════════════

func test_absolute_point_categories_stay_unitless() -> void:
	## 治疗加成 / 伤害加成是绝对点数——缀上 [code]%[/code] 是把「+3 点」写成「+3%」，
	## 那是[b]新的[/b]假信息（比漏一个 % 更糟：它把数量级说反了）。[br]
	# Arrange / Act / Assert
	assert_eq(TextScript.amount_text(
			EvaluatorScript.EffectCategory.HEAL_BONUS, 4), "4",
			"治疗加成是绝对点数，不缀 %")
	assert_eq(TextScript.amount_text(
			EvaluatorScript.EffectCategory.DAMAGE_BONUS, 4), "4",
			"伤害加成是绝对点数，不缀 %")
	assert_eq(TextScript.amount_text(EvaluatorScript.EffectCategory.DRAW, 2), "2",
			"抽牌张数是无量纲整数，不缀 %")


func test_extra_line_keeps_both_units_apart_in_one_line() -> void:
	## 同一行里既有绝对点数又有百分比时，两笔各自带自己的单位——
	## 「一刀切」的实现（全加或全不加）会在这里露馅。[br]
	# Arrange
	var bonus: Dictionary = {
		"atk": 0, "def": 0,
		"extra": {
			EvaluatorScript.EffectCategory.HEAL_BONUS: 4,
			EvaluatorScript.EffectCategory.DAMAGE_REDUCE: REDUCE_PCT,
		},
	}
	# Act
	var text: String = TextScript.extra_line_of(bonus)
	# Assert
	assert_true(text.contains("治疗加成") and text.contains(" 4"),
			"治疗加成应写成无单位的 4：%s" % text)
	assert_false(text.contains("4%"), "治疗加成不该被缀上 %%：%s" % text)
	assert_true(text.contains("%d%%" % REDUCE_PCT), "减伤那一笔仍应带 %%：%s" % text)


# ═══════════════════════════════════════════════════════════════════════════════
# ③ 真实模板走一遍（字段名漂移会被这一条逮住）
# ═══════════════════════════════════════════════════════════════════════════════

func test_real_reduction_card_renders_with_percent() -> void:
	## 真资产 [code]huan_hua_mi_zong_bu[/code] 的效果行带 [code]%[/code]，
	## 且那个数是模板自己的 [code]value[/code]。[br]
	## [br][b]为什么必须用真模板断一次[/b]：上面几条喂的是手工造的字典——
	## 模板字段改名（[code]value[/code] → 别的）时它们全绿，而玩家看到的是「减伤 0」。
	# Arrange
	var template: Variant = CardSystem.get_template(REDUCE_CARD)
	assert_not_null(template, "前置：真实资产 %s 应已加载" % REDUCE_CARD)
	if template == null:
		return
	var entries: Array = ComposerScript.effects_of(template)
	assert_gt(entries.size(), 0, "前置：该卡应有至少一条效果")
	if entries.is_empty():
		return
	var declared: int = int((entries[0] as Object).get(&"value"))
	assert_eq(declared, REDUCE_PCT, "前置：该卡的基础减伤应为 %d%%" % REDUCE_PCT)
	# Act
	var lines: Array = TextScript.effect_lines(template)
	# Assert
	assert_gt(lines.size(), 0, "该卡的效果行不该为空")
	var text: String = "\n".join(lines.map(func(l: Variant) -> String: return str(l)))
	assert_true(text.contains("%d%%" % REDUCE_PCT),
			"真减伤卡的效果行应带 %d%%：%s" % [REDUCE_PCT, text])


func test_reduction_card_categories_are_registered_as_percent() -> void:
	## 减伤类别在「百分比表」里，倍率[b]不在[/b]——倍率走的是「造成 1.5 倍伤害」
	## 那条措辞路径（见 [code]_multiplier_text]），塞进同一张表会让两处口径打架。[br]
	# Arrange / Act / Assert
	assert_true(TextScript.PERCENT_CATEGORIES.has(
			EvaluatorScript.EffectCategory.DAMAGE_REDUCE),
			"减伤应是百分比类别")
	assert_false(TextScript.PERCENT_CATEGORIES.has(
			EvaluatorScript.EffectCategory.DAMAGE_MULTIPLIER),
			"伤害倍率走倍率措辞，不该进百分比表（会变成「伤害倍率 150%」）")
