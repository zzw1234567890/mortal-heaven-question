extends RefCounted
## CombatHoverController —— 战斗悬停的[b]调度层[/b]（浮窗跟手、收放、手牌抬起）。[br]
## [br][b]职责[/b]：输入层每次鼠标移动把命中结果交给本层，本层负责三件事——[br]
##   · [b]抬手牌[/b]：悬停的那张卡抬起来并置顶（手牌是叠着排的，不抬永远看不全）；[br]
##   · [b]填浮窗[/b]：把命中结果交给取数层拼行，再贴到光标旁；[br]
##   · [b]收浮窗[/b]：光标离层 / 拖拽中 / 停用输入 / 移出任何元素。[br]
## [br][b]为什么从输入层拆出来[/b]：输入层已到 500 行软上限，而这一组与「出牌手势」
## 是两件事——手势关心[b]按下之后[/b]发生什么，悬停关心[b]没按下时[/b]屏幕上多什么。
## 拆开后浮窗那一路有了单一落点：谁在什么时候显示什么，读这一个文件就够。[br]
## [br][b]为什么不是继承链[/b]：本层要读输入层的按压状态（拖拽时不显示）与门面
## （手牌区），两者都住在输入层里；走继承链则祖先段碰不得后代段的成员（解析期硬约束），
## 只得把成员全往上搬、拆完输入层反而更绕。持引用转发更直白。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：不缓存命中结果、不持有手牌和角色数值，
## 每次现读；浮窗与取数层两个实例是[b]被装配的协作方[/b]，不是本层产生的游戏状态。[br]
## [br]来源: design/ux/combat-ui.md §悬浮详情面板、GDD combat-ui-system.md §手牌区、
## ADR-0031 §2。

## 宿主输入层（局部坐标换算与「手牌区在哪」都问它）。
var _host: Control = null
## 战场门面（需实现 [code]hand_area[/code]——手牌抬起的落点）。
var _layout: Variant = null
## 按压状态机（拖拽中不显示浮窗——那一刻玩家要看的是落点高亮）。
var _gesture: RefCounted = null
## 浮窗（绘制端；未注入时悬停只抬起手牌卡）。
var _tooltip: Variant = null
## 取数层（命中结果 → 行；未注入时浮窗不显示）。
var _info: RefCounted = null


## 构造——传入宿主输入层、门面与按压状态机。[br]
## [br][b]三者都从外部来[/b]：本层不自己 new 它们（各建一个等于把同一份状态持两遍）。
func _init(p_host: Control, p_layout: Variant, p_gesture: RefCounted) -> void:
	_host = p_host
	_layout = p_layout
	_gesture = p_gesture


## 注入浮窗与其取数层（装配侧建好后接上）。[br]
## [br][b]为什么取数层与本层分家[/b]：浮窗内容要认识卡牌模板、战斗状态表与绑定表
## 三件依赖，而本层只该知道「光标落在谁身上」——分开后浮窗也能被独立单测
## （喂它一个命中字典就能断言那几行字）。
func set_tooltip(p_tooltip: Variant, p_info: RefCounted = null) -> void:
	_tooltip = p_tooltip
	_info = p_info


## 注入装佩适配层（槽位浮窗要按「第 N 格」反查绑定记录，用的正是同一份）。[br]
## [br][b]为什么不在本层存它[/b]：取数层自己要用（[code]binding_at_slot[/code]），
## 存两处会让同一批依赖注入两遍——本层只转发。
func set_equip(p_equip: Object) -> void:
	if _info == null or not _info.has_method(&"set_equip"):
		return
	_info.call(&"set_equip", p_equip)


## 浮窗是否已装配（未装配时悬停仍会抬起手牌卡——旧测试桩不接也能跑）。
func is_armed() -> bool:
	return _tooltip != null and _info != null


## 一次鼠标移动：抬手牌 + 更新浮窗。[br]
## [br][param p_hit] 命中结果 [code]{card_id, enemy_id, ally_id, slot}[/code]。 [br]
## [param p_global_pos] 视口坐标（浮窗位置要的是宿主局部坐标，换算在本层做）。[br]
## [br][b]非出牌阶段照常显示[/b]：GDD §手牌区状态表明写「灵能预览：不可拖拽但可悬停
## 查看详情」——玩家正靠它规划下回合。
func update(p_hit: Dictionary, p_global_pos: Vector2) -> void:
	_set_hovered(int(p_hit.get("card_id", -1)))
	if not is_armed():
		return
	# 拖拽中不显示：拎着一张卡时浮窗会挡在落点旁边，而这一刻玩家要看的是
	# 「落在谁身上」（落点高亮已经在回答）。
	if _gesture != null and bool(_gesture.call(&"is_pressed")):
		clear()
		return
	var lines: Variant = _info.call(&"lines_for", p_hit)
	var rows: Array = lines if lines is Array else []
	# 浮窗挂在输入层之下，位置要的是本层局部坐标——命中给的是视口坐标。
	var local: Vector2 = _host.get_global_transform_with_canvas().affine_inverse() \
			* p_global_pos
	(_tooltip as Object).call(&"show_lines", rows, local)


## 收起浮窗（光标离层 / 停用输入 / 拖拽开始）。[br]
## [br][b]不留残影[/b]：浮窗若只在「换了一个悬停对象」时才更新，玩家把鼠标挪开之后
## 它会一直挂在屏幕上，而他下一次看到的字已经不对了。
func clear() -> void:
	if _tooltip != null:
		(_tooltip as Object).call(&"clear")


## 把悬停的卡实例 ID 交给手牌区（-1 = 没有悬停）。[br]
## [br][b]与浮窗分开判空[/b]：手牌抬起只用门面，浮窗未装配时这一步照样要做。
func _set_hovered(p_card_instance_id: int) -> void:
	if _layout == null or not (_layout as Object).has_method(&"hand_area"):
		return
	var hand: Variant = (_layout as Object).call(&"hand_area")
	if hand == null or not (hand as Object).has_method(&"set_hovered_card"):
		return
	(hand as Object).call(&"set_hovered_card", p_card_instance_id)
