## CharacterStatusModel 取数面（继承链第二段）——[b]境界 / 属性 / 角色三块对外读数口[/b]。
##
## [b]本层职责[/b]：界面「能被问什么」。[br]
##   · 境界与修为（[method realm_status] / [method player_realm] / [method realm_name] /
##     [method max_realm_level]）——GSM 缺失时返回全零的合法形状；境界名现查境界表，
##     查不到时回退「境界 N」（不臆造名字）；[br]
##   · 属性（[method attributes] / [method attributes_source]）——现查境界表那一档的全部键
##     （[code]name[/code] 除外，它已作为境界名单独展示），表是唯一数值来源，本层不做换算；[br]
##   · 角色（[method characters] / [method dead_count] / [method character_detail] /
##     [method _roster_entry] / [method equip_entries]）——读法与投影在 [code]CharacterRoster[/code]
##     与 [code]CharacterEquipEntries[/code]，本层只负责解析依赖与降级。
##
## [b]本层为什么在链尾之前[/b]：这一组只[b]向下[/b]调用链首段的解析口与境界表口（例如
## [method realm_status] → [method player_realm] → [method _player_field] → [method _resolve_gsm]），
## 而链尾的构造与后置注入不调任何取数口——被调方全在祖先段，链序自洽。
##
## 来源: ADR-0031 §2、GDD combat-system.md §7（跨战斗死亡持久）、
## GDD deployment-system.md §10（不可用角色）、先例 [code]character_roster.gd[/code]。

extends "res://src/feature/inventory/character_status_model_contract.gd"


## 境界概况——[code]{realm, realm_name, cultivation, max_cultivation, cultivation_text,
## at_max_realm, is_fallen}[/code]。[br]
## [br]GSM 缺失时返回全零的合法形状（面板据此显示「数据不可用」而非崩溃）。[br]
## [br][b]境界名现查境界表[/b]（不引第二份名单）；查不到时回退「境界 N」——
## 表里没有的等级不该让整行变成空白。
func realm_status() -> Dictionary:
	var level: int = player_realm()
	var cultivation: int = int(_player_field("cultivation", 0))
	var max_cultivation: int = int(_player_field("max_cultivation", 0))
	return {
		"realm": level,
		"realm_name": realm_name(level),
		"cultivation": cultivation,
		"max_cultivation": max_cultivation,
		"cultivation_text": "%d / %d" % [cultivation, max_cultivation],
		"at_max_realm": level >= max_realm_level(),
		"is_fallen": bool(_player_field("is_fallen", false)),
	}


## 当前境界等级（GSM 不可用返回 0——「未知」而非「炼气」）。
func player_realm() -> int:
	return int(_player_field("realm", 0))


## 境界等级 → 中文名（境界表查不到时回退「境界 N」，不臆造名字）。
func realm_name(p_level: int) -> String:
	var table: Dictionary = realm_table()
	if not table.has(p_level):
		return "境界 %d" % p_level if p_level > 0 else "未知境界"
	return str((table[p_level] as Dictionary).get(REALM_NAME_KEY, "境界 %d" % p_level))


## 最高境界等级（境界表的键数——表是唯一真理来源，不写死 5）。
func max_realm_level() -> int:
	return realm_table().size()


# ═══════════════════════════════════════════════════════════════════════════════
# 属性（现查境界表）
# ═══════════════════════════════════════════════════════════════════════════════

## 当前境界的全部属性行——[code]Array[{key, label, value_text}][/code]。[br]
## [br][b]遍历境界表那一档的全部键[/b]（[code]name[/code] 除外，它已作为境界名展示）：
## 表是唯一数值来源，本模块不维护第二份属性清单，也不做任何换算。[br]
## [br]键序按境界表的书写顺序（GDScript Dictionary 保序）——玩家看到的分组与
## 策划在表里写的分组一致。[br]
## [br]整数写作纯数字，字符串原样透传（[code]map_unlock[/code] 是地名），
## 浮点保留两位（当前表内没有浮点项，留作前向兼容）。
func attributes() -> Array:
	var out: Array = []
	for key: Variant in attributes_source().keys():
		var text_key: String = str(key)
		if text_key == REALM_NAME_KEY:
			continue
		out.append({
			"key": text_key,
			"label": CatalogScript.attribute_label(text_key),
			"value_text": _format_value(attributes_source()[key]),
		})
	return out


## 当前境界在境界表里的原始条目（[code]{键: 值}[/code]；查不到为空字典）。[br]
## [br]面板与测试的取数口——[b]它返回的就是表里的原值[/b]，本模块不做二次加工。
func attributes_source() -> Dictionary:
	var table: Dictionary = realm_table()
	var level: int = player_realm()
	if not table.has(level):
		return {}
	return (table[level] as Dictionary).duplicate(true)


# ═══════════════════════════════════════════════════════════════════════════════
# 角色（名册 + 生命 + 阵亡）
# ═══════════════════════════════════════════════════════════════════════════════

## 全部角色位角色——[code]Array[{character_id, name, slot_index, current_hp, max_hp,
## hp_text, hp_known, attack, is_dead, status_text}][/code]。[br]
## [br]读法与投影在 [code]CharacterRoster[/code]（本模块只负责解析依赖与降级）。
func characters() -> Array:
	return RosterScript.entries(_resolve_gsm(), _resolve_card_system(),
			_resolve_deployment_system(), _resolve_binding_manager(),
			_resolve_hp_carryover().read_all())


## 阵亡角色数（面板顶部摘要用——与 [method characters] 同一判据）。
func dead_count() -> int:
	var count: int = 0
	for entry: Variant in characters():
		if bool((entry as Dictionary).get("is_dead", false)):
			count += 1
	return count


## 单个角色的详情——名册条目（生命/出战态）+ 卡牌模板字段的原样投影。[br]
## [br][b]为什么在模型里而不是面板里[/b]：详情里的每个数都来自别人的地盘（模板、
## HP 账本、阵亡名单），面板若自己去查就是第二处「谁读了存档」的现场；本方法把它们
## 收在一处，面板只负责把值写成句子（[code]CharacterStatusRows.detail_rows[/code]）。[br]
## [br][b]找不到该角色[/b]：返回空字典（面板据此不发详情，不臆造一行）。
func character_detail(p_character_id: int) -> Dictionary:
	var base: Dictionary = _roster_entry(p_character_id)
	if base.is_empty():
		return {}
	return RosterScript.detail(base, _template_by_instance(p_character_id))


## 某角色某槽类的装佩条目（已装备在前、可装备在后）。[br]
## [br][param p_slot_type] [code]BindingRecord.BindingSlot[/code]：0 功法 / 1 法宝。[br]
## [br][b]零缓存现读[/b]：每次调用都重读绑定表与收藏池——刚装完一件再看就得是新值。[br]
## [br]读法与投影在 [code]CharacterEquipEntries[/code]（本模块只负责解析依赖与降级，
## 同 [method characters] 与 [code]CharacterRoster[/code] 的分工）。
func equip_entries(p_character_id: int, p_slot_type: int) -> Array:
	return EquipEntriesScript.entries(_resolve_gsm(), _resolve_card_system(),
			_resolve_binding_manager(), p_character_id, p_slot_type)


# ═══════════════════════════════════════════════════════════════════════════════
# 内部辅助
# ═══════════════════════════════════════════════════════════════════════════════

## 名册里某个角色的条目（不在名册里返回空字典——调用方走「查无此人」分支）。[br]
## [br]复用 [method characters] 的投影（而不是自己再读一遍名册与 HP 账本）：
## 「谁在名册上」与「血量怎么算」的口径只有一处，详情页与列表页因此不可能给出
## 两个不同的生命值。
func _roster_entry(p_character_id: int) -> Dictionary:
	for raw: Variant in characters():
		if raw is Dictionary and int((raw as Dictionary).get("character_id", -1)) == p_character_id:
			return raw
	return {}
