extends RefCounted
## CharacterEquipRows —— 角色「功法 / 法宝」两节的行文案组装（从
## [CharacterStatusRows] 拆出的第三块）。[br]
## [br][b]为什么单独一处[/b]：装佩节的行与其余三节形状不同——它的行[b]带拖拽载荷[/b]
## （面板据此知道「拎起来的是哪一条」），且「装入哪位道友」的候选列表也要在这里组装；
## 塞进 [code]character_status_rows.gd[/code] 会让那个文件同时长两种形态的行
## （同 [code]character_roster.gd[/code] 的拆分先例）。[br]
## [br][b]纯函数、只读传入的模型[/b]：本模块不 new 节点、不访问 Autoload——条目由模型
## 现读（[code]CharacterStatusModel.equip_entries[/code] 一路读到绑定表与收藏池）。[br]
## [br][b]只做文案，不做判定[/b]：能不能装、为什么不能装，全部由结算层
## [code]CharacterEquip[/code] 回答；本模块只把「已装备 / 可装备」写成句子，
## 并把结算要用的字段原样放进载荷。[br]
## [br][b]文案本地化豁免[/b]：与 character_status_rows / inventory_catalog 同源口径。[br]
##
## 来源: design/ux/interaction-patterns.md §装备拖拽（Equip Drag）、
## GDD binding-system.md §1、.claude/rules/ui-code.md（色盲可读——状态写进文本）、
## 先例 [code]character_status_rows.gd[/code]（文案单点）。

## 结算层的槽位名与卡牌类型字面值（单一定义处——本模块不另立一份）。
const EquipScript := preload("res://src/feature/inventory/character_equip.gd")

## 小节标识（与 [code]CharacterStatusScreen.SECTIONS[/code] 的 id 一致）。
const SECTION_TECHNIQUE: String = "technique"
const SECTION_ARTIFACT: String = "artifact"

## 载荷键——面板与拖拽模块靠它认出「这一行是可拖的装佩条目」。[br]
## [br][b]为什么用 [code]kind[/code] 而不是「有没有 card_type」[/b]：角色行的载荷里
## 也有 [code]character_id[/code]，用字段存在性判类型迟早会把两种行搞混；显式标一个
## 种类，判据只此一处。
const KEY_KIND: String = "kind"
const KIND_EQUIP_ENTRY: String = "equip_entry"
const KIND_CHARACTER: String = "character"
## 已装备条目的绑定 ID（卸下时要按它定位——拖拽模块与面板都从这里取，不各写一份）。
const KEY_BINDING_ID: String = "binding_id"

## 状态文案（首段是「已装备 / 可装备」，第二段给出槽位归属——文字承载状态，
## 不靠颜色单独区分）。
const TEXT_EQUIPPED: String = "已装备"
const TEXT_EQUIPPABLE: String = "可装备"
## 叠加张数后缀（一张不写——屏上不留 ×1 这种噪声）。
const TEXT_STACK: String = " ×%d"

## 「装入哪位道友」的选项文案与提示。
const TEXT_OPTION_TITLE: String = "装入哪位道友"
const TEXT_OPTION_HINT: String = "↑ ↓ 选道友，回车装入，Esc 取消。"
const TEXT_OPTION_NONE: String = "没有可装佩的道友——全员阵亡或名册为空。"
## 卸下选项（已装备条目才有——键盘路径的卸下入口）。
const TEXT_UNEQUIP_OPTION: String = "卸下（放回行囊）"
const KIND_UNEQUIP: String = "unequip"


## 按小节取行（[param p_section_id] 非装佩节返回空数组——调用方不传错）。
static func rows_for(p_section_id: String, p_model: RefCounted,
		p_character_id: int) -> Array:
	match p_section_id:
		SECTION_TECHNIQUE:
			return equip_rows(p_model, p_character_id, EquipScript.SLOT_GONGFA)
		SECTION_ARTIFACT:
			return equip_rows(p_model, p_character_id, EquipScript.SLOT_FABAO)
	return []


## 某槽类的行——已装备在前、可装备在后（次序由读取层定，本模块不改排）。[br]
## [br][b]返回[/b]: Array[Dictionary]，每项
## [code]{text: String, payload: Dictionary}[/code]——载荷带 [constant KIND_EQUIP_ENTRY]，
## 面板与拖拽模块据此识别可拖行。
static func equip_rows(p_model: RefCounted, p_character_id: int,
		p_slot_type: int) -> Array:
	if p_model == null or p_character_id < 0:
		return []
	var out: Array = []
	for raw: Variant in p_model.call(&"equip_entries", p_character_id, p_slot_type):
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		out.append({
			"text": _entry_text(entry, p_slot_type),
			"payload": {
				KEY_KIND: KIND_EQUIP_ENTRY,
				"name": str(entry.get("name", "")),
				"card_type": int(entry.get("card_type", -1)),
				"template_id": str(entry.get("template_id", "")),
				"instance_ids": (entry.get("instance_ids", []) as Array).duplicate(),
				"equipped": bool(entry.get("equipped", false)),
				KEY_BINDING_ID: int(entry.get("binding_id", -1)),
				"slot_type": p_slot_type,
			},
		})
	return out


## 「装入哪位道友」的候选行——[b]只列未阵亡的角色[/b]（阵亡者不可出战，装上去也无从
## 生效；列表里给一个选不得的选项只会让玩家以为界面坏了）。[br]
## [br][b]返回[/b]: Array[Dictionary]，每项
## [code]{text, payload: {kind: KIND_CHARACTER, character_id, character_name}}[/code]。
static func option_rows(p_model: RefCounted) -> Array:
	var out: Array = []
	if p_model == null:
		return out
	for raw: Variant in p_model.call(&"characters"):
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		if bool(entry.get("is_dead", false)):
			continue
		out.append({
			"text": "%s · 生命 %s · %s" % [str(entry.get("name", "")),
					str(entry.get("hp_text", "")), str(entry.get("status_text", ""))],
			"payload": {
				KEY_KIND: KIND_CHARACTER,
				"character_id": int(entry.get("character_id", -1)),
				"character_name": str(entry.get("name", "")),
			},
		})
	return out


## 装佩对象的名字（小节提示文案用——查不到返回空串，调用方回退成「未选定」）。
static func target_name(p_model: RefCounted, p_character_id: int) -> String:
	if p_model == null or p_character_id < 0:
		return ""
	for raw: Variant in p_model.call(&"characters"):
		if raw is Dictionary \
				and int((raw as Dictionary).get("character_id", -1)) == p_character_id:
			return str((raw as Dictionary).get("name", ""))
	return ""


# ═══════════════════════════════════════════════════════════════════════════════
# 内部
# ═══════════════════════════════════════════════════════════════════════════════

## 一行条目文案——「名称 · 稀有度 · 状态（槽位）」+ 叠加张数。[br]
## [br]空段自动跳过（稀有度未登记时不留「· ·」这种空档——同
## [code]InventoryPanelLayout.add_readout_row[/code] 的口径）。
static func _entry_text(p_entry: Dictionary, p_slot_type: int) -> String:
	var parts: Array = ["「%s」" % str(p_entry.get("name", ""))]
	var rarity_name: String = str(p_entry.get("rarity_name", ""))
	if not rarity_name.strip_edges().is_empty():
		parts.append(rarity_name)
	var status: String = TEXT_EQUIPPED if bool(p_entry.get("equipped", false)) \
			else TEXT_EQUIPPABLE
	parts.append("%s（%s位）" % [status, EquipScript.slot_name(p_slot_type)])
	var text: String = " · ".join(parts)
	if int(p_entry.get("count", 1)) > 1:
		text += TEXT_STACK % int(p_entry.get("count", 1))
	return text
