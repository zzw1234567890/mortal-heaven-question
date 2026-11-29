extends "res://src/feature/inventory/character_status_model_access.gd"
## CharacterStatusModel —— 角色状态界面的只读取数半边（境界 / 修为 / 生命 / 属性 / 阵亡）。[br]
## [br][b]三块数据，各有各的归属[/b]：[br]
##   · [b]境界与修为[/b]——[code]player.realm[/code] / [code]player.cultivation[/code] /
##     [code]player.max_cultivation[/code]（ADR-0010：境界值所有权在 GSM）。[br]
##   · [b]各属性[/b]——[b]现查 [code]RealmSystem.realm_table[/code][/b]，本模块一个数值都不写。
##     [method attributes] 遍历当前境界那一档的全部键（[code]name[/code] 除外，它已作为
##     境界名单独展示），因此「表里加一个键，界面上就多一行」——不存在第二条数值来源。[br]
##   · [b]角色[/b]——名册走 [code]DeployRosterReader[/code]（[code]deck.slots[/code] → 卡牌模板），
##     生命走 [code]CombatHpCarryover.read_all[/code]（[code]player.character_hp[/code] 的
##     唯一读侧），阵亡走 [code]DeploymentSystem.get_unavailable_characters()[/code]。[br]
## [br][b]生命为什么要另取[/b]：名册里的 [code]hp[/code] 是模板 [code]base_hp[/code]（满血基准），
## 而界面要显示的是「打完一场之后的残血」——那是 [code]CombatHpCarryover[/code] 的职责
## （它自述为 [code]player.character_hp[/code] 的唯一读侧）。本模块[b]不写 HP[/b]，
## 只在读不到时回退模板基准并标明来源，让「10/10」与「未记过账的满血」可区分。[br]
## [br][b]防御力缺席（已登记的缺口）[/b]：境界表没有防御项，[code]CardTemplate[/code] 也没有
## [code]base_defense[/code]（该字段只存在于敌方 [code]EnemyTemplate[/code]）——故本界面
## 不显示防御，也不拿 [code]max_deploy[/code] 之类冒充。见类末「已知边界」。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：全只读，每次调用现读，不缓存快照。[br]
## [br][b]文案本地化豁免[/b]：与 inventory_catalog / shop_panel_screen 同源口径。[br]
## [br][b]已知边界[/b]：① 防御力无来源（见上）；② 灵能只到「上限」（[code]cost_per_turn[/code]），
## 战斗内的当前灵能属战斗域，不在本界面；③ 角色属性只到模板基础值，未叠功法/法宝/本命加成
## （那是战斗内的结算口径）。[br]
##
## 来源: ADR-0010 §境界值所有权、ADR-0001 §第一层数据读取、GDD realm-system.md §2 境界属性表、
## GDD combat-system.md §7（跨战斗死亡持久）、GDD deployment-system.md §10（不可用角色）、
## ADR-0031 §2、先例 [code]deploy_roster_reader.gd[/code] / [code]combat_hp_carryover.gd[/code]。



## 构造——依赖全部可后置注入（[method set_dependencies]）。
func _init(p_gsm: Node = null, p_realm_system: Node = null) -> void:
	gsm = p_gsm
	realm_system = p_realm_system


## 后置注入（生产路径：Autoload 就绪后再接上）。
func set_dependencies(p_gsm: Node, p_card_system: Node, p_realm_system: Node,
		p_deployment_system: Node, p_binding_manager: Node = null) -> void:
	gsm = p_gsm
	card_system = p_card_system
	realm_system = p_realm_system
	deployment_system = p_deployment_system
	binding_manager = p_binding_manager


# ═══════════════════════════════════════════════════════════════════════════════
# 境界与修为
# ═══════════════════════════════════════════════════════════════════════════════
