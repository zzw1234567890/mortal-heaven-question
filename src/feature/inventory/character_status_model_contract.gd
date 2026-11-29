## CharacterStatusModel 声明面（继承链首段）——[b]6 常量 / 6 字段 / 解析口与叶子[/b]。
##
## [b]本层职责[/b]：整条链的共享声明，外加[b]不依赖任何取数口[/b]的那一批成员。[br]
##   · 5 个 preload 常量 + [constant RealmSystemScript] + 1 条词条——各段方法体全靠它们；[br]
##   · 6 个依赖注入字段——测试按名注入桩，生产由 [method set_dependencies]（链尾）接上；[br]
##   · 六个 [code]_resolve_*[/code] 解析口与静态的 [method _autoload]：注入优先，否则 Autoload
##     查找；无 SceneTree / 未注册时返回 null，不抛错；[br]
##   · 单层取数口——[method realm_table]（境界表的静态降级来源）、[method _player_field]、
##     [method _template_by_instance]、静态的 [method _format_value]。
##
## [b]本层为什么落在链首[/b]：链尾与访问段的每个取数口最后都落回这些解析口与常量，而
## GDScript 解析期只认本段或[b]祖先段[/b]。声明面独立成段是既有先例
## （[code]formation_system_contract.gd[/code] / [code]shop_screen_contract.gd[/code]）。
##
## [b]链序[/b]：[br]
## [code]  character_status_model_contract.gd [/code] ← 本层：声明 + 解析口 / 叶子[br]
## [code]  character_status_model_access.gd   [/code] ← 取数面：境界 / 属性 / 角色[br]
## [code]  character_status_model.gd          [/code] ← 链尾：构造与后置注入[br]
##
## 来源: ADR-0010 §境界值所有权、ADR-0001 §第一层数据读取、ADR-0031 §2、
## GDD realm-system.md §2、先例 [code]deploy_roster_reader.gd[/code]。

extends RefCounted


## 属性标签表（数值一律现查境界表——本模块只借用词条）。
const CatalogScript := preload("res://src/feature/inventory/inventory_catalog.gd")
## 角色名册的读取与详情投影（角色那一整块，见该文件类文档）。
const RosterScript := preload("res://src/feature/inventory/character_roster.gd")
## 功法 / 法宝条目的读取投影（装佩面板的取数口——读法跨三个域，见该类文档）。
const EquipEntriesScript := preload("res://src/feature/inventory/character_equip_entries.gd")
## HP 持久化的唯一读侧。
const HpScript := preload("res://src/feature/combat/combat_hp_carryover.gd")

## 境界名不在属性列表里重复（它已作为「当前境界」单独展示）。
const REALM_NAME_KEY: String = "name"

## 依赖注入（测试用桩；null 时按 Autoload 查找）。
var gsm: Node = null
var card_system: Node = null
var realm_system: Node = null
var deployment_system: Node = null
var binding_manager: Node = null
## HP 账本读取器（[code]CombatHpCarryover[/code] 形态：有 [code]read_all()[/code]）。[br]
## [br][b]为什么要能注入[/b]：该模块自己去找 [code]/root/GameStateManager[/code]
## （它自述为 [code]player.character_hp[/code] 的唯一读侧，不接注入），而本模型的
## 其余依赖都是注入式的——若把它写死在内部，单元测试就得去改真实存档才能验
## 「残血显示」。注入后两条路径都干净：生产传真实实例，测试传桩。
var hp_carryover: RefCounted = null




## 按实例 ID 取卡牌模板——卡牌系统缺失 / 实例不在收藏里时返回 null（不臆造字段）。
func _template_by_instance(p_character_id: int) -> Variant:
	var system: Node = _resolve_card_system()
	if system == null or not system.has_method(&"get_template_by_instance_id"):
		return null
	return system.call(&"get_template_by_instance_id", p_character_id)


## 值 → 展示文本（见 [method attributes] 注记）。
static func _format_value(p_value: Variant) -> String:
	if p_value is int:
		return str(p_value)
	if p_value is float:
		return "%.2f" % p_value
	return str(p_value)


## 读 [code]player.<键>[/code]——GSM 缺失 / 域不是字典时返回 [param p_fallback]。[br]
## [br]边界：不直接写 GSM 属性（ADR-0001 §第二层原子写入管的是[b]写[/b]），
## 但读走第一层（同 DeployRosterReader / CombatHpCarryover 的读侧先例）。
func _player_field(p_key: String, p_fallback: Variant) -> Variant:
	var store: Node = _resolve_gsm()
	if store == null:
		return p_fallback
	var player: Variant = store.get("player")
	if not (player is Dictionary):
		return p_fallback
	return (player as Dictionary).get(p_key, p_fallback)


## 境界表——经 [code]RealmSystem[/code]；系统缺失时退到脚本常量（先例
## [code]exploration_breakthrough_status.gd[/code] 的同一降级口径）。[br]
## [br]降级而非返回空：境界表是编译时常量，系统未注册不代表数据不存在——
## 面板在 Autoload 未就绪的测试环境里仍应显示出真实属性。
func realm_table() -> Dictionary:
	var system: Node = _resolve_realm_system()
	if system != null:
		var table: Variant = system.get("realm_table")
		if table is Dictionary:
			return table
	return RealmSystemScript.realm_table


## GSM——注入优先，否则 Autoload 查找。
func _resolve_gsm() -> Node:
	if gsm != null:
		return gsm
	return _autoload(&"GameStateManager")


## 卡牌系统——同上。
func _resolve_card_system() -> Node:
	if card_system != null:
		return card_system
	return _autoload(&"CardSystem")


## 境界系统——同上。
func _resolve_realm_system() -> Node:
	if realm_system != null:
		return realm_system
	return _autoload(&"RealmSystem")


## 部署系统——同上（阵亡名单的唯一来源）。[br]
## [br][b]为什么也要回落[/b]：漏接这条依赖不会报错，只会让全部角色显示「可出战」
## （阵亡标记静默失效）——那是最难在界面上发现的一类缺陷，故不依赖调用方记得接。
func _resolve_deployment_system() -> Node:
	if deployment_system != null:
		return deployment_system
	return _autoload(&"DeploymentSystem")


## 绑定管理器——同上（缺失只是没有绑定角标，读取器已按可空处理）。
func _resolve_binding_manager() -> Node:
	if binding_manager != null:
		return binding_manager
	return _autoload(&"BindingManager")


## HP 账本读取器——注入优先，否则本地 new（它自己去找 GSM）。[br]
## [br]new 出来的实例无状态（每次 [code]read_all()[/code] 现读），复用一个实例
## 只是省一次分配，不影响读取口径。
func _resolve_hp_carryover() -> RefCounted:
	if hp_carryover != null:
		return hp_carryover
	return HpScript.new()


## Autoload 动态查找（无 SceneTree / 未注册时返回 null，不抛错）。
static func _autoload(p_node_name: StringName) -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(String(p_node_name)))


## RealmSystem 脚本常量——境界表的静态降级来源（[code]realm_table[/code] 是 const）。
const RealmSystemScript := preload("res://src/core/realm_system.gd")
