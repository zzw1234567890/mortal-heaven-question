class_name BindingBonusSummary
extends RefCounted
## BindingBonusSummary —— 已装备功法 / 法宝的加成汇总（纯取数，不算结算）。[br]
## [br][b]职责[/b]：回答「这个角色身上绑的功法法宝，一共给了他什么」——输出
## [code]{atk: int, def: int, extra: Dictionary}[/code]：平加成归 [code]atk[/code] /
## [code]def[/code]，其余效果按类别归 [code]extra[/code]。战斗读数值处
## （[code]CombatRosterState[/code]）与角色卡显示处（悬停浮窗）[b]共用本函数[/b]——
## 各算一遍必然出现「卡面说 +3、打出来没加」这类两张皮。[br]
## [br][b]数值全部经效果评估器算[/b]：逐条
## [method CardEffectEvaluator.evaluate_effect]，取 [code]stat_changes[/code] 的增量——
## 与行囊界面（[code]combat_bag_rules._stat_text[/code]）读的是同一次评估，故界面上的
## 「攻击 +3」与真正加到 ATK 上的那个 3 是同一个数。[br]
## [br][b]平加成归哪个桶由声明属性决定，不靠猜[/b]：评估器的 BUFF / DEBUFF 分支
## 固定写 [code]stat_changes["ATK"][/code]（词表现状），故属性名从效果类型读——
## 末段为 [code]def[/code] / [code]defense[/code] / 含「防御」即归 [code]def[/code]，
## 其余归 [code]atk[/code]（裸 [code]buff[/code] 仍是攻击，与既有口径逐位一致；
## 带属性的写法沿用 [code]debuff_atk[/code] 已有的「[code]类别_属性[/code]」约定）。
## 评估器将来自己写 DEF 键时，本层按 [code]stat_changes[/code] 的键名归类即可，
## 那段回退已经写好了。[br]
## [br][b]两个桶的数值口径不同，是刻意的[/b]：[br]
##   · [code]atk[/code] / [code]def[/code] 是[b]结算数[/b]——含本命乘数与同名叠层放大
##     （系数经 [BindingStackFactor] 取，交评估器乘），与战斗读到的逐位一致；[br]
##   · [code]extra[/code] 是[b]声明数[/b]——不做叠层放大。各路径的放大口径本就不同
##     （减伤要放大、倍率取最强一条、控制强度不放大），在本层统一乘一遍等于臆造；
##     要展示「当前生效值」的调用方应去问对应路径（如 [code]BindingDamageReduction[/code]）。[br]
## [code]extra[/code] 的值语义只到「哪一类、多少」——解释单位归显示层。[br]
## [br][b]信息不足不猜[/b]（同 [code]combat_attack_coverage.gd[/code] 的既有口径）：
## BindingManager 不可用 / 角色无绑定 / 模板查不到 → 该来源不贡献任何数值，不填默认值、
## 不拿卡面描述去反推数据。法宝描述写着「防御 +2」而模板数据里没有该分量时，
## [code]def[/code] 就是 0——宁可少一行，也不印一个没生效的数字。[br]
## [br][b]只读不写[/b]（ADR-0031 §2 零状态所有权）：不缓存角色数值、不写存档、不碰 GSM
## ——每次现读绑定表。[br]
## [br]来源: ADR-0013 §同名叠加乘法公式、GDD binding-system.md §3/§10、
## GDD combat-system.md §2、先例 [code]binding_damage_reduction.gd[/code] /
## [code]combat_attack_coverage.gd[/code]。

## 同名叠层放大系数取数模块——与 [method BindingManager.get_binding_context] 的唯一共用口径。
const StackFactor := preload("res://src/feature/binding/binding_stack_factor.gd")

## 效果评估器——平加成与效果词表的唯一入口（本模块不重复解析数值口径）。
const EvaluatorScript: GDScript = preload("res://src/feature/card_effect_engine/card_effect_evaluator.gd")

## 多效果取列表——[code]effects[/code] 为空时合成旧扁平条目的兼容通道。
const ComposerScript: GDScript = preload("res://src/feature/card_effect_engine/card_effect_composer.gd")

## 效果条目类型——取「打出即生效」的触发时机常量。
const EntryScript: GDScript = preload("res://src/core/card_system/effect_entry.gd")

## 评估快照类型——平加成只读卡片自身数值，但上下限仍走快照契约。
const SnapshotScript: GDScript = preload("res://src/feature/card_effect_engine/game_state_snapshot.gd")

## 平加成属性键（与 [code]EffectEvaluation.stat_changes[/code] /
## [code]CombatStatBonus.STAT_*[/code] 同口径）。
const STAT_ATK: String = "ATK"
const STAT_DEF: String = "DEF"

## 效果类型里指向防御的后缀与中文词（判定顺序：先具体后泛——同评估器词表口径）。
const DEF_TOKENS: Array[String] = ["def", "defense", "防御"]

## 父节点引用——BindingManager 实例（经公共查询 API 取数）；为空时按 Autoload 查。
var _parent: Node = null

## 模板解析回调——[code]func(template_id) -> Variant[/code]（可空）。[br]
## [br][b]为什么要这一口[/b]：生产走 CardSystem Autoload，而单元测试要能直接喂进
## Dictionary 形状的模板（真实 .tres 目前只有单个 buff 值，光靠真模板测不出
## 「模板怎么给、汇总就怎么取」）。为空时回退 [method BindingStackFactor.read_template]。
var _template_reader: Callable = Callable()

## 惰性创建的效果评估器实例（无状态，可复用）。
var _evaluator: RefCounted = null


## 构造——传入 BindingManager 引用与可选的模板解析回调。[br]
## [br][b]两者都可省[/b]：BindingManager 为空时 [method summarize] 现查 Autoload；
## 模板解析为空时走 [method BindingStackFactor.read_template]（生产默认路径）。
func _init(p_parent: Node = null, p_template_reader: Callable = Callable()) -> void:
	_parent = p_parent
	_template_reader = p_template_reader


## 汇总某角色全部生效绑定带来的加成。[br]
## [br][param character_id] 角色 ID。[br]
## [br][b]返回[/b]: [code]{atk, def, extra}[/code]——[code]extra[/code] 的键是
## [code]EffectCategory[/code] 枚举值，值是该类别在本次汇总里的声明值合计（同类别累加）；
## 每次都返回[b]新字典[/b]，调用方可以随便改。[br]
## 无绑定 / 取不到绑定表 / 角色 ID 非法时返回同形状的零值结果。
func summarize(character_id: int) -> Dictionary:
	var result: Dictionary = {"atk": 0, "def": 0, "extra": {}}
	if character_id < 0:
		return result
	var manager: Node = _manager()
	if manager == null:
		return result
	if not manager.has_method(&"get_binding_ids_by_character") \
			or not manager.has_method(&"get_binding"):
		return result
	for raw_id: Variant in manager.call(&"get_binding_ids_by_character", character_id):
		var record: Variant = manager.call(&"get_binding", int(raw_id))
		if record == null or not (record is Object):
			continue
		# 暂挂（角色离场期）不生效——与减伤路径同一条参与条件。
		if bool((record as Object).get(&"is_suspended")):
			continue
		_add_record(record as Object, character_id, result)
	return result


## 汇总某角色[b]单一条[/b]绑定带来的加成——槽位浮窗用（只讲这一格）。[br]
## [br][b]为什么与 [method summarize] 同一套内部[/b]：单件与整身走的是同一段
## [code]_add_record[/code]——各写一遍会让「槽位说攻击 +3、整卡合计只多 2」这种
## 两张皮出现（同一份数据、两种算法是最难归因的一类缺陷）。[br]
## [br][param p_binding_id] 绑定 ID（来自 [code]BindingManager.get_binding_ids_by_character[/code]）。[br]
## [br][b]返回[/b]：同形状的 [code]{atk, def, extra}[/code]；绑定不存在 / 已暂挂 /
## 绑定表不可用时为零值（信息不足不猜，同 [method summarize]）。
func summarize_binding(p_binding_id: int) -> Dictionary:
	var result: Dictionary = {"atk": 0, "def": 0, "extra": {}}
	if p_binding_id < 0:
		return result
	var manager: Node = _manager()
	if manager == null or not manager.has_method(&"get_binding"):
		return result
	var record: Variant = manager.call(&"get_binding", p_binding_id)
	if record == null or not (record is Object):
		return result
	if bool((record as Object).get(&"is_suspended")):
		return result
	# 减益的符号由效果类型决定，不在本层翻——与整身汇总同一条口径。
	_add_record(record as Object, int((record as Object).get(&"bound_character_id")), result)
	return result


## 静态便捷入口——不想自己 new 的调用方走这里（每次现建，不缓存任何东西）。[br]
## [br][param p_manager] 可选的 BindingManager（测试注入用）；为空时查 Autoload。[br]
## [br][b]内部用 [method new] 而不是类名[/b]：本文件顶部的 [code]class_name[/code]
## 在自己的方法体里引用会踩解析时序（[code]Identifier not found[/code]），
## 而 [method new] 走的是隐式自构造，无此问题。
static func for_character(character_id: int, p_manager: Node = null) -> Dictionary:
	return new(p_manager).summarize(character_id)


## 静态便捷入口——单条绑定（同 [method for_character] 的取舍）。[br]
## [br][param p_manager] 可选的 BindingManager（测试注入用）；为空时查 Autoload。
static func for_binding(p_binding_id: int, p_manager: Node = null) -> Dictionary:
	return new(p_manager).summarize_binding(p_binding_id)


# === 内部 =====================================================================

## 单条绑定的贡献——逐条评估，平加成并入 [code]atk[/code] / [code]def[/code]，
## 其余按类别进 [code]extra[/code]。
func _add_record(record: Object, character_id: int, result: Dictionary) -> void:
	var template: Variant = _read_template(record.get(&"card_template_id"))
	if template == null:
		return  # 模板查不到——信息不足不猜，该来源零贡献。
	var context: Dictionary = {"is_native": bool(record.get(&"is_native"))}
	# 本命乘数 × 叠层系数——与 get_binding_context 同一条式子，系数取数共用 StackFactor。
	var multiplier: float = float(record.get(&"native_multiplier")) \
			* StackFactor.stack_factor(int(record.get(&"stack_count")), template)
	var snapshot: RefCounted = _snapshot(character_id, multiplier)
	for entry: Variant in ComposerScript.effects_of(template):
		# 击杀类等条件触发不参与——干跑不知道它会不会发生，计入等于凭空多给一份。
		if not bool(entry.call(&"matches_trigger", EntryScript.TRIGGER_ON_PLAY)):
			continue
		var data: Dictionary = entry.call(&"to_card_data", context)
		var category: int = int(_get_evaluator().category_of(data))
		if category == EvaluatorScript.EffectCategory.UNEVALUABLE:
			continue  # 「还没有这个名字」，不是一种效果——不猜成别的类别。
		if _is_flat(category):
			_add_flat(data, character_id, snapshot, result)
		else:
			_add_extra(int(category), data, result)


## 平加成累加——数值取评估器算出的增量（含本命与叠层放大），桶按声明属性选。
func _add_flat(data: Dictionary, character_id: int, snapshot: RefCounted,
		result: Dictionary) -> void:
	var eval: RefCounted = _get_evaluator().evaluate_effect(data, character_id, snapshot)
	var changes: Variant = eval.get("stat_changes")
	if not (changes is Dictionary):
		return
	var table: Dictionary = changes
	# 评估器现固定写 ATK 键（词表现状）；将来它自己写 DEF 时这里按真实键名走。
	if table.has(STAT_DEF) and not table.has(STAT_ATK):
		result["def"] = int(result["def"]) + int(table[STAT_DEF])
		return
	var bucket: String = "atk" if _stat_key_of(data) == STAT_ATK else "def"
	result[bucket] = int(result[bucket]) + int(table.get(STAT_ATK, 0))


## 非平加成按类别归类（平加成不走这里——它们已经在 [code]atk[/code] / [code]def[/code] 里了）。[br]
## [br]数值取声明值（本命匹配且声明了本命值时取本命值——与评估器同一条覆盖规则），
## [b]不做叠层放大[/b]（理由见类文档的「两个桶的数值口径不同」）。
func _add_extra(category: int, data: Dictionary, result: Dictionary) -> void:
	var extra: Dictionary = result["extra"]
	extra[category] = int(extra.get(category, 0)) + _declared_value(data)


## 该类别是否已并入平加成桶（评估器的词表里 BUFF / DEBUFF 就是属性增量）。
static func _is_flat(category: int) -> bool:
	return category == EvaluatorScript.EffectCategory.BUFF \
			or category == EvaluatorScript.EffectCategory.DEBUFF


## 平加成该归哪个属性桶——效果类型末段指向防御的归 [code]def[/code]，其余归 [code]atk[/code]。[br]
## [br][b]为什么看类型而不是看键名[/b]：评估器的 BUFF 分支只有 ATK 一个键
## （[code]stat_changes = {"ATK": delta}[/code]），只看键名则「防御 +2」会被算成攻击。
static func _stat_key_of(data: Dictionary) -> String:
	var effect_type: String = str(data.get("effect_type", "")).to_lower()
	for token: String in DEF_TOKENS:
		if effect_type.contains(token):
			return STAT_DEF
	return STAT_ATK


## 条目声明值（本命匹配且声明了本命值时取本命值——与评估器同一条覆盖规则）。
static func _declared_value(data: Dictionary) -> int:
	if bool(data.get("is_native", false)) and int(data.get("native_value", 0)) > 0:
		return int(data["native_value"])
	return int(data.get("value", 0))


## 评估快照——只带该角色的绑定倍率（平加成不吃 HP/ATK，故其余字段给零）。[br]
## [br][b]每个绑定各建一份[/b]：倍率是按条算的（本命 × 叠层），不是按角色。
static func _snapshot(character_id: int, multiplier: float) -> RefCounted:
	return SnapshotScript.build({
		character_id: {"hp": 0, "max_hp": 0, "atk": 0, "binding_multiplier": multiplier},
	})


## 模板解析——注入回调优先，否则走 [BindingStackFactor] 的 Autoload 路径。
func _read_template(template_id: Variant) -> Variant:
	if _template_reader.is_valid():
		return _template_reader.call(template_id)
	return StackFactor.read_template(template_id)


## BindingManager 取数——注入优先，否则现查 Autoload（测试环境缺失时返回 null）。
func _manager() -> Node:
	if _parent != null:
		return _parent
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(^"BindingManager")


## 惰性获取评估器。
func _get_evaluator() -> RefCounted:
	if _evaluator == null:
		_evaluator = EvaluatorScript.new()
	return _evaluator
