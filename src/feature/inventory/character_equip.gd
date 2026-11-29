extends "res://src/feature/inventory/character_equip_flow.gd"
## CharacterEquip —— 角色面板「功法 / 法宝」装佩与卸下的结算层。[br]
## [br][b]为什么需要它[/b]：角色状态页此前是[b]纯只读[/b]的——玩家看得见某人身上有
## 几门功法，却没有任何入口把行囊里的功法装上去。GDD 里功法/法宝本就是「绑定到角色
## 提供效果」的卡（design/gdd/card-system.md §卡牌类型），背包与角色面板是它的一条
## 正当入口，而不是战斗界面的附属功能。[br]
## [br][b]合法性与数值判定在这里，不在面板[/b]（ADR-0031 §2 零状态所有权）：面板只发
## 「哪一条装给谁」的意图，本模块回答「能不能装、为什么不能、装完该说什么」。
## 全部中文拒绝文案是本模块的产出，面板逐字显示、不改写。[br]
## [br][b]写入只走 BindingManager 公开面[/b]：装用 [code]bind_card[/code] /
## [code]stack_card[/code]，卸用 [code]remove_binding[/code]——本模块[b]不碰存档[/b]
## （不认识 [code]player.*[/code]，也不认识收藏池）。[br]
## [br][b]为什么卸下不用 overwrite_binding[/b]：只有覆盖路径会调
## [code]card_discard_cb[/code] 把卡推进弃牌堆；卸下的语义是「原样退回行囊」，
## 故走 [method BindingManager.remove_binding]。[br]
## [br][b]类型 → 槽位映射为什么在本模块[/b]：[code]bind_card[/code] 只收调用方给的
## [code]slot_type[/code] 整数，从不看卡的 [code]CardType[/code]——「这张卡该进哪个槽」
## 是交互侧的判定，落在这里（也只有这一处）。[br]
## [br][b]同门可叠[/b]：同一角色已装同名卡且未达 [code]stack_limit[/code] 时走
## [code]stack_card[/code]（递增叠层，不占新槽位）——这是绑定系统的既有规则，
## 本模块只负责问对问题，不自立规则。[br]
## [br][b]槽位上限要先缓存[/b]：[code]BindingManager[/code] 的上限来自
## [code]cache_slot_limits(realm_level)[/code]，未被调用过时会退回
## [code]DEFAULT_SLOT_LIMIT = 1[/code]（境界 5 该有 3 个功法位却只能装 1 个）。
## 故本模块在每次装佩前按当前境界补一次缓存——缓存是幂等的读，不会改存档。[br]
## [br][b]返回形状[/b]：[code]{ok, changed, message}[/code]——面板只显示
## [code]message[/code]，判断「要不要刷新」看 [code]changed[/code]。[br]
## [br][b]文案本地化豁免[/b]：与 inventory_pill_use / character_status_rows 同源口径。[br]
##
## 来源: ADR-0013 §关键接口、ADR-0031 §2、GDD binding-system.md §1 绑定数据结构、
## GDD card-system.md §卡牌类型、先例 [code]inventory_pill_use.gd[/code]（意图 → 结算
## → 文案）、[code]deploy_roster_reader.gd[/code]（名册取数）。



## 构造——依赖全部可后置注入（[method set_dependencies]）。
func _init(p_gsm: Node = null, p_card_system: Node = null,
		p_binding_manager: Node = null) -> void:
	gsm = p_gsm
	card_system = p_card_system
	binding_manager = p_binding_manager


## 后置注入（生产路径：Autoload 就绪后再接上）。
func set_dependencies(p_gsm: Node, p_card_system: Node, p_binding_manager: Node) -> void:
	gsm = p_gsm
	card_system = p_card_system
	binding_manager = p_binding_manager


# ═══════════════════════════════════════════════════════════════════════════════
# 映射（纯函数——面板与结算层共用，不各写一份）
# ═══════════════════════════════════════════════════════════════════════════════
