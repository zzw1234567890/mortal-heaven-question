extends RefCounted
## CombatTooltipText —— 战斗悬停浮窗的[b]文案组装[/b]（纯函数，不碰任何系统）。[br]
## [br][b]职责[/b]：把「鼠标停在什么上面」翻译成一串可读的中文行——三种悬停各一组：[br]
##   · [b]手牌[/b]（[method hand_card_lines]）：卡名 · 类型与费用 · 描述 · 每条效果一行；[br]
##   · [b]角色卡整卡[/b]（[method character_lines]）：全部属性 + 来自功法 / 法宝的加成；[br]
##   · [b]槽位格[/b]（[method slot_lines]）：只有那一件的名字与它自己的加成。[br]
## [br][b]为什么单独成文件[/b]：文案是「说什么」，浮窗是「画在哪儿」——后者每帧重绘、
## 要跟手、要躲开屏幕边缘，前者同一份输入永远同一行字（可被单测逐字断言，
## 同 [code]node_graph_hover_text.gd[/code] 的取舍）。[br]
## [br][b]数值全部现读现拼[/b]：加成那一行取的是 [code]BindingBonusSummary[/code] 的
## 输出——与战斗真正加在面板上的[b]同一次汇总[/b]，卡面说「攻击 +3」而打出来加 4
## 这类两张皮不会出现。[br]
## [br][b]信息不足不猜[/b]（同 [code]combat_bag_rules.gd[/code]）：数值取不到（0 /
## 模板缺失）时[b]少一行[/b]，不写「回复 0 点生命」这种假信息。[br]
## [br][b]文案本地化豁免[/b]：与 [code]combat_bag_rules[/code] / [code]combat_play_result[/code]
## / [code]hand_card.gd[/code] 同源口径——战斗 UI 的短句集中在这些纯函数模块里，
## 界面只显示不自拼措辞。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：全静态纯函数，不 new 节点、不访问 Autoload。[br]
##
## 来源: design/ux/combat-ui.md §悬浮详情面板、design/gdd/combat-ui-system.md §手牌区
## （悬停放大 + 详情全文）、GDD binding-system.md §1、ADR-0031 §2、
## 先例 [code]combat_bag_rules.gd[/code]（表 + 文案单点）。

## 效果词表与类别枚举的唯一入口（本模块不重复解析类别）。
const EvaluatorScript: GDScript = preload(
		"res://src/feature/card_effect_engine/card_effect_evaluator.gd")
## 多效果取列表（[code]effects[/code] 为空时合成旧扁平条目的兼容通道）。
const ComposerScript: GDScript = preload(
		"res://src/feature/card_effect_engine/card_effect_composer.gd")
## 触发时机常量（条件触发条目不进浮窗——它这一手还没发生）。
const EntryScript: GDScript = preload("res://src/core/card_system/effect_entry.gd")
## 卡牌类型标签（手牌卡面与浮窗必须是同一套词——各写一份必然漂移）。
const HandCardScript: GDScript = preload("res://src/ui/combat/layout/hand_card.gd")
## 属性中文名（与行囊界面的「攻击 +3」同源）。
const BagRules: GDScript = preload("res://src/feature/combat/combat_bag_rules.gd")

## 属性增量里指向防御的后缀与中文词（与 [code]BindingBonusSummary[/code] 同一判据）。
const DEF_TOKENS: Array[String] = ["def", "defense", "防御"]

## 非平加成类别的中文名（[code]extra[/code] 的键是类别号——解释归这里）。
const CATEGORY_LABELS: Dictionary = {
	EvaluatorScript.EffectCategory.DAMAGE: "伤害",
	EvaluatorScript.EffectCategory.HEAL: "治疗",
	EvaluatorScript.EffectCategory.BUFF: "增益",
	EvaluatorScript.EffectCategory.DEBUFF: "减益",
	EvaluatorScript.EffectCategory.CONTROL: "控制",
	EvaluatorScript.EffectCategory.DRAW: "抽牌",
	EvaluatorScript.EffectCategory.BIND: "绑定",
	EvaluatorScript.EffectCategory.FORMATION: "阵法",
	EvaluatorScript.EffectCategory.DAMAGE_REDUCE: "减伤",
	EvaluatorScript.EffectCategory.DAMAGE_MULTIPLIER: "伤害倍率",
	EvaluatorScript.EffectCategory.DAMAGE_BONUS: "伤害加成",
	EvaluatorScript.EffectCategory.HEAL_BONUS: "治疗加成",
	EvaluatorScript.EffectCategory.FORMATION_ATTUNE: "阵法契合",
}

## 数值单位是[b]百分比[/b]的类别（值后面要缀 [code]%[/code]）。[br]
## [br][b]为什么要有这张表[/b]：评估器把 [code]effect_value[/code] 的语义按类别分家——
## 减伤是百分比整数（[code]15[/code] = 15%），而伤害 / 治疗加成是绝对点数
## （[code]3[/code] = 3 点）。同一个数字「15」不加单位就会被读成 15 [b]点[/b]，
## 而它实际是 15%（老板 2026-11-30：「减伤显示成「减伤 15」会被读成 15 点」）。[br]
## [br][b]只收百分比减伤这一类[/b]：伤害倍率虽然也是百分比整数，但它在效果行里走
## [method _multiplier_text]（「造成 1.5 倍伤害」）——那是另一条措辞，不在本表口径内；
## 控制强度 / 抽牌张数这类是无量纲的整数，缀上 [code]%[/code] 反而是新的假信息。[br]
## [br][b]表与评估器同源[/b]：取自 [code]CardEffectEvaluator[/code] 的类别枚举，
## 不裸写整数——将来新增百分比类别时，改这里一处即可。
const PERCENT_CATEGORIES: Array[int] = [
	EvaluatorScript.EffectCategory.DAMAGE_REDUCE,
]

## 技能 / 描述兜底（模板描述为空时不硬塞一句假话）。
const NO_DESCRIPTION: String = ""


# ═══════════════════════════════════════════════════════════════════════════════
# ① 手牌悬停：卡名 · 类型与费用 · 描述 · 每条效果
# ═══════════════════════════════════════════════════════════════════════════════

## 手牌一张卡的浮窗文案。[br]
## [br][param p_snapshot] 手牌快照条目（[code]{name, cost, type, card_kind, ...}[/code]）。[br]
## [param p_template] 卡牌模板（可空——空时只用快照里有的字段，描述与效果那两段缺席）。[br]
## [br][b]返回[/b]：若干行；第 1 行永远是卡名（空名落「卡 #ID」占位，不留空浮窗）。
static func hand_card_lines(p_snapshot: Dictionary, p_template: Variant = null) -> Array:
	var lines: Array = []
	var card_name: String = str(p_snapshot.get("name", "")).strip_edges()
	if card_name.is_empty():
		card_name = "卡 #%d" % int(p_snapshot.get("card_instance_id", -1))
	lines.append(card_name)
	lines.append(_type_cost_line(p_snapshot, p_template))
	var description: String = str(_field(p_template, "description", NO_DESCRIPTION)) \
			.strip_edges()
	if not description.is_empty():
		lines.append(description)
	lines.append_array(effect_lines(p_template))
	return lines


## 类型 + 费用那一行（「功法 · 灵力 3」）。[br]
## [br][b]费用为 0 也写出来[/b]：「0 费」对玩家是有用的信息（可以随时打），
## 漏掉它会被读成「这张卡没有费用字段」。
static func _type_cost_line(p_snapshot: Dictionary, p_template: Variant) -> String:
	var type_id: int = int(_field(p_template, "type", p_snapshot.get("type", 0)))
	var type_label: String = HandCardScript.TYPE_LABELS[
			clampi(type_id, 0, HandCardScript.TYPE_LABELS.size() - 1)]
	var cost: int = int(_field(p_template, "cost", p_snapshot.get("cost", 0)))
	return "%s · 灵力 %d" % [type_label, maxi(cost, 0)]


## 模板每条效果的一行人话（打出即生效的条目才写——条件触发这一手还没发生）。[br]
## [br][b]未知类型不写[/b]：词表外的效果不猜成「增益」——浮窗上多印一条没生效的
## 加成，比少印一条更糟（玩家会按它做决策）。[br]
## [br][param p_template] 卡牌模板（可为 [code]CardTemplate[/code] 或同形字典）。
static func effect_lines(p_template: Variant) -> Array:
	var lines: Array = []
	if p_template == null:
		return lines
	for entry: Variant in ComposerScript.effects_of(p_template):
		if not bool(entry.call(&"matches_trigger", EntryScript.TRIGGER_ON_PLAY)):
			continue
		var text: String = effect_line(entry.call(&"to_card_data", {}))
		if not text.is_empty():
			lines.append(text)
	return lines


## 单条效果的人话（「造成 150% 伤害」/「回复 4 点生命」/「攻击 +3」）。[br]
## [br][b]返回[/b]：空串 = 这一条不写（未建模 / 数值为 0）。
static func effect_line(p_data: Dictionary) -> String:
	var evaluator: RefCounted = EvaluatorScript.new()
	var category: int = int(evaluator.call(&"category_of", p_data))
	var value: int = int(p_data.get("value", p_data.get("effect_value", 0)))
	match category:
		EvaluatorScript.EffectCategory.DAMAGE:
			return "造成 %d 点伤害" % value if value > 0 else ""
		EvaluatorScript.EffectCategory.DAMAGE_MULTIPLIER:
			return "造成 %s 倍伤害" % _multiplier_text(value) if value > 0 else ""
		EvaluatorScript.EffectCategory.DAMAGE_BONUS:
			return "伤害 +%d" % value if value > 0 else ""
		EvaluatorScript.EffectCategory.DAMAGE_REDUCE:
			return "受到伤害降低 %d%%" % value if value > 0 else ""
		EvaluatorScript.EffectCategory.HEAL:
			return "回复 %d 点生命" % value if value > 0 else ""
		EvaluatorScript.EffectCategory.HEAL_BONUS:
			return "治疗 +%d" % value if value > 0 else ""
		EvaluatorScript.EffectCategory.BUFF:
			return _flat_text(p_data, value, 1)
		EvaluatorScript.EffectCategory.DEBUFF:
			return _flat_text(p_data, value, -1)
		EvaluatorScript.EffectCategory.CONTROL:
			return "施加控制（强度 %d）" % value if value > 0 else "施加控制"
		EvaluatorScript.EffectCategory.DRAW:
			return "抽 %d 张牌" % value if value > 0 else ""
		EvaluatorScript.EffectCategory.FORMATION_ATTUNE:
			return "视为满足阵法条件"
		_:
			return ""  # 未建模——不猜成别的类别（同评估器口径）。


## 倍率人话（150 → 「1.5」、100 → 「1.0」）。[br]
## [br][b]为什么不用整数百分比[/b]：玩家读「造成 1.5 倍伤害」比「造成 150% 倍伤害」
## 快——两者是同一个数（评估器按 [code]value / 100.0[/code] 算）。
static func _multiplier_text(p_pct: int) -> String:
	return String.num(float(p_pct) / 100.0, 2)


## 平加成人话（[code]{ATK: 3}[/code] → 「攻击 +3」；防御分量按效果类型认）。[br]
## [br][param p_sign] +1 = 增益 / -1 = 减益（评估器的 DEBUFF 分支写负数增量）。
static func _flat_text(p_data: Dictionary, p_value: int, p_sign: int) -> String:
	if p_value <= 0:
		return ""
	var key: String = "DEF" if _is_defense(p_data) else "ATK"
	var label: String = str(BagRules.STAT_LABELS.get(key, key))
	return "%s %+d" % [label, p_sign * p_value]


## 效果类型是否指向防御（判据与 [code]BindingBonusSummary[/code] 一致——
## 评估器的 BUFF 分支固定写 ATK 键，属性只能从类型读）。
static func _is_defense(p_data: Dictionary) -> bool:
	var effect_type: String = str(p_data.get("effect_type", "")).to_lower()
	for token: String in DEF_TOKENS:
		if effect_type.contains(token):
			return true
	return false


# ═══════════════════════════════════════════════════════════════════════════════
# ② 角色卡整卡悬停：全部属性 + 汇总加成
# ═══════════════════════════════════════════════════════════════════════════════

## 角色整卡浮窗文案。[br]
## [br][param p_name] 显示名（空则落「角色 #ID」占位——调用方给什么就写什么）。[br]
## [param p_hp] [code]{current, max}[/code]。[br]
## [param p_atk] / [param p_def]: [b]含加成后[/b]的攻击与防御（战斗读数值处现读的那两个）。[br]
## [param p_bonus] [code]BindingBonusSummary[/code] 的输出（[code]{atk, def, extra}[/code]）。[br]
## [br][b]为什么把「当前值」与「加成」都写上[/b]：只写合计，玩家不知道装上去有没有用；
## 只写加成，玩家不知道一共多少。两行一起才回答「我现在多强」与「装备贡献了多少」。
static func character_lines(p_name: String, p_hp: Dictionary, p_atk: int, p_def: int,
		p_bonus: Dictionary) -> Array:
	var lines: Array = []
	lines.append(p_name if not p_name.strip_edges().is_empty() else "角色")
	lines.append("生命 %d/%d · 攻击 %d · 防御 %d" % [
			int(p_hp.get("current", 0)), int(p_hp.get("max", 0)), p_atk, p_def])
	var bonus_line: String = bonus_line_of(p_bonus)
	if not bonus_line.is_empty():
		lines.append(bonus_line)
	return lines


## 加成那一行（「来自功法 / 法宝：攻击 +3 · 防御 +1」）；没有加成时返回空串。[br]
## [br][b]空串而不是「无加成」[/b]：没装东西的角色浮窗上多一行「无加成」是噪音。
static func bonus_line_of(p_bonus: Dictionary) -> String:
	var parts: Array = []
	var atk: int = int(p_bonus.get("atk", 0))
	var def: int = int(p_bonus.get("def", 0))
	if atk != 0:
		parts.append("%s %+d" % [str(BagRules.STAT_LABELS.get("ATK", "ATK")), atk])
	if def != 0:
		parts.append("%s %+d" % [str(BagRules.STAT_LABELS.get("DEF", "DEF")), def])
	if parts.is_empty():
		return ""
	return "来自功法 / 法宝：%s" % " · ".join(parts)


## 非平加成那一行（「其它效果：治疗 4 · 减伤 15%」）；没有时返回空串。[br]
## [br][b]百分比类别缀 [code]%[/code][/b]：评估器把 [code]effect_value[/code] 的语义
## 按类别分家，同一个 [code]15[/code] 在减伤里是 15%、在治疗加成里是 15 点——
## 不加单位玩家会照「点」去读（见 [constant PERCENT_CATEGORIES]）。[br]
## [br][b]类别名查不到时回退类别号[/b]：将来新增类别时玩家会读到一个数字，
## 但不会静默吞掉一条已经生效的效果（同 [code]combat_bag_rules._stat_text[/code]）。
static func extra_line_of(p_bonus: Dictionary) -> String:
	var extra: Variant = p_bonus.get("extra", {})
	if not (extra is Dictionary) or (extra as Dictionary).is_empty():
		return ""
	var parts: Array = []
	for key: Variant in (extra as Dictionary).keys():
		var category: int = int(key)
		var amount: int = int((extra as Dictionary)[key])
		if amount == 0:
			continue
		parts.append("%s %s" % [_category_label(category),
				amount_text(category, amount)])
	if parts.is_empty():
		return ""
	return "其它效果：%s" % " · ".join(parts)


## 数值 + 单位（百分比类别缀 [code]%[/code]，其余原样）。[br]
## [br][b]为什么单位判定收在这里[/b]：浮窗的三处（效果行 / 其它效果行 / 槽位行）
## 都写同一批类别，各写一遍单位必然有一处漏掉——而「少一个 %」不会报错，
## 只会让玩家按错的数量级做决策。[br]
## [br][b]返回含数值本身[/b]：调用方直接拼字符串，不必自己 [code]str()[/code]
## （避免出现「15」与「15%」两种写法混在同一行里）。
static func amount_text(p_category: int, p_amount: int) -> String:
	return ("%d%%" % p_amount) if PERCENT_CATEGORIES.has(p_category) \
			else str(p_amount)


## 类别中文名（未登记回退成 [code]类别 N[/code]——不吞掉已生效的效果）。
static func _category_label(p_category: int) -> String:
	return str(CATEGORY_LABELS.get(p_category, "类别 %d" % p_category))


# ═══════════════════════════════════════════════════════════════════════════════
# ③ 槽位格悬停：只写这一件
# ═══════════════════════════════════════════════════════════════════════════════

## 单个槽位的浮窗文案——[b]只有这一件的名字与它自己的加成[/b]。[br]
## [br][b]为什么不带角色总属性[/b]：悬停在某一格上问的是「这一格是什么」，
## 把整张卡的信息再铺一遍，等于玩家每次看一格都要在两句无关数字里找那一句
## （2026-11-30 交互裁定：槽位浮窗只讲这一格）。[br]
## [br][param p_card_name] 那一件的名字（空则落「已装备」——绑定记录里可能没留名）。[br]
## [param p_bonus] [b]只含这一件[/b]的汇总（[code]summarize_binding[/code] 的输出）。[br]
## [br][b]加成取不到时只留名字[/b]：不为一件查不到数值的装备编一行「攻击 +0」。
static func slot_lines(p_card_name: String, p_bonus: Dictionary) -> Array:
	var lines: Array = []
	var name_text: String = p_card_name.strip_edges()
	lines.append(name_text if not name_text.is_empty() else "已装备")
	var parts: Array = []
	var atk: int = int(p_bonus.get("atk", 0))
	var def: int = int(p_bonus.get("def", 0))
	if atk != 0:
		parts.append("%s %+d" % [str(BagRules.STAT_LABELS.get("ATK", "ATK")), atk])
	if def != 0:
		parts.append("%s %+d" % [str(BagRules.STAT_LABELS.get("DEF", "DEF")), def])
	var extra: String = extra_line_of(p_bonus)
	if not extra.is_empty():
		parts.append(extra)
	if not parts.is_empty():
		lines.append(" · ".join(parts))
	return lines


# ═══════════════════════════════════════════════════════════════════════════════
# 内部：模板字段读取
# ═══════════════════════════════════════════════════════════════════════════════

## 模板字段读取（[code]CardTemplate[/code] 走 [method Object.get]，字典走键）。[br]
## [br][b]两种承载都支持[/b]：生产是 Object，测试与内联卡是 Dictionary——只支持一种
## 会让测试必须先造一个 Resource 才能断言一行字。
static func _field(p_template: Variant, p_key: String, p_default: Variant) -> Variant:
	if p_template == null:
		return p_default
	var value: Variant = null
	if p_template is Dictionary:
		value = (p_template as Dictionary).get(p_key)
	else:
		value = (p_template as Object).get(p_key)
	return p_default if value == null else value
