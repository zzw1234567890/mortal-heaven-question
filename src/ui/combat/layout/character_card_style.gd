extends RefCounted
## CharacterCardStyle —— 角色状态卡的视觉规格（常量唯一来源，纯数据）。[br]
## [br][b]为什么单独成文件[/b]：[code]character_status_card.gd[/code] 越过单文件
## 300 行软上限（coding-standards），而六层绘制用到的尺寸/配色占了其中一大块；
## 「长什么样」与「什么时候变」是两件事——改配色不必翻状态更新逻辑。[br]
## [br][b]数据驱动[/b]（R-02 §2）：取值来自 UX 规格表与 GDD 调优参数表，
## 绘制侧只引用不内联。[br]
## [br]来源: ADR-0031、design/ux/combat-ui.md §角色状态卡、
## production/qa/evidence/r02-batching-spec.md、combat-ui-layout Story 002/003。

## === 卡牌尺寸（UX Layout Zones：120×168 前排基准）=========================

const BASE_CARD_WIDTH: float = 120.0
## 缩放系数——老板 2026-11-28「战斗页面角色卡牌可以放大一点，现在太小了」。
## 所有几何常量都乘它，改一处即整体放大，不必逐个调。
const CARD_SCALE: float = 0.86
const CARD_WIDTH: float = BASE_CARD_WIDTH * CARD_SCALE
const BASE_CARD_HEIGHT: float = 168.0
## L2 侧栏宽（px）。
const SIDE_BAR_WIDTH: float = 28.0 * CARD_SCALE
## L2 图标尺寸（20×20px，间距 4px——UX 规格表）。
const ICON_SIZE: float = 20.0 * CARD_SCALE
const ICON_GAP: float = 4.0 * CARD_SCALE
## L2 图标每侧上限（UX：功法/法宝各最多 3）。
const SIDE_ICON_LIMIT: int = 3
## L4 buff 图标上限（UX：最多 3-5——取 5 上限）。
const BUFF_LIMIT: int = 5
## L4/L5 角标尺寸（R-02 corner_badge 20×20）。
const BADGE_SIZE: float = 20.0 * CARD_SCALE

## --- 文字行高（三段里的「名字」与「数值」两段都用它）---------------------------
## [b]不乘 CARD_SCALE[/b]：字号由屏幕高度分档（[CombatUiFont.font_size_responsive]：
## ≥1080 → 15pt / 720–1079 → 13pt），与卡的几何缩放无关——乘上去只会得到
## 「几何小了、字没小」的错位。[br]
## [br][b]22 是量出来的，不是拍的[/b]：Godot 缺省字体在 15pt 下行高 22px、
## 13pt 行高 18px（`Font.get_height`）。取大者，任何档位都装得下，卡片也不会
## 为小屏临时变矮。[br]
## [br][b]为什么这两段必须写进布局[/b]：老板 2026-11-30 反馈「生命值 / 攻击力这行字
## 快溢出卡牌下沿了」——此前数值行按「条顶 + 基线偏移」摆放，而条高只够装血条，
## 文字自然探出卡外。
const LABEL_HEIGHT: float = 22.0
## L3 底部条内的几何：HP 条相对条顶的下移量 / 条高 / 数值行与血条的间隔 /
## 数值行距卡底的内边距 / 数值行的水平内边距。[br]
## [br][b]底条水平内边距比侧栏窄[/b]：侧栏图标止于卡上部（三格到 69px 上下），
## 底部条整宽都空着——再留 28px 的侧栏宽会把数值行挤到 55px 里，长一点的
## 「100/100 · 27」直接横向探出卡外。[br]
## [br][b]底边距取 6 而不是更大[/b]：这是验收下限（任务书「底边距卡底 ≥ 6px」），
## 直接把同一个数当唯一来源——绘制与断言读它，不会各写一份后漂移。
const HP_TRACK_TOP: float = 6.0 * CARD_SCALE
const HP_TRACK_HEIGHT: float = 8.0 * CARD_SCALE
const STAT_GAP: float = 2.0
const STAT_BOTTOM_INSET: float = 6.0
const STAT_SIDE_PADDING: float = 4.0

## L3 底部条高——[b]自下而上反推[/b]，不再是一个手填的数：
## 血条（条顶 + 下移 + 条高）→ 间隔 → 数值行 → 距卡底的内边距。[br]
## [br]此前是 40×CARD_SCALE = 34.4，只装得下血条：15pt 的数值行（22px）
## 放进去必然探出条外、进而探出卡外（见 [constant LABEL_HEIGHT] 的注记）。
const BOTTOM_BAR_HEIGHT: float = HP_TRACK_TOP + HP_TRACK_HEIGHT + STAT_GAP \
		+ LABEL_HEIGHT + STAT_BOTTOM_INSET

## 名牌与数值行之间的最小间隔（px）——名牌底与底部条顶之间留一点，别贴死。
const NAME_BAND_GAP: float = 4.0
## L5 名牌位置：底部条正上方。名牌与数值行一样是「实字」的一段，占满一行高；
## 三段（立绘 / 名牌 / 血条+数值）拼起来才是卡高。[br]
## [br][b]为什么放底部而不是顶部[/b]：放顶部会压住立绘的头（120×168 的卡上
## 头顶只留得下 26px，人脸正好在那条带上）。
const NAME_LABEL_TOP: float = BASE_CARD_HEIGHT * CARD_SCALE - BOTTOM_BAR_HEIGHT \
		- LABEL_HEIGHT - NAME_BAND_GAP

## 立绘最小带宽（px）——三段之外的余量，低于它人脸就只剩一条。[br]
## [br][b]卡高按「名字 + 数值 + 血条」三段的最小需求算，再与缩放基准取大者[/b]：
## 三段是硬需求（少了哪一段都读不出来），而 168×0.86 是老板 2026-11-28 要的
## 「大一点」的基准——取 max 让两者都不被牺牲。
const PORTRAIT_MIN_HEIGHT: float = 72.0
## 卡高——三段最小需求 vs 缩放基准，取大者（当前两者分别 140.04 / 144.48）。
## [br][br][b]上限是排布给的[/b]：前排卡 100% + 后排卡 85% + 行距 16 必须塞进
## [code]ALLY_AREA_HEIGHT_RATIO[/code] 的 290px（1080 档），即卡高 ≤ ~148；
## 再高前后两排就会叠在一起。
const CARD_HEIGHT: float = maxf(BASE_CARD_HEIGHT * CARD_SCALE,
		PORTRAIT_MIN_HEIGHT + LABEL_HEIGHT + NAME_BAND_GAP + BOTTOM_BAR_HEIGHT)
## L4 角标外边距/间距（R-02 corner_badge）。
const BADGE_INSET: float = 2.0 * CARD_SCALE
const BADGE_GAP: float = 2.0 * CARD_SCALE
const BADGE_BOTTOM_INSET: float = 4.0 * CARD_SCALE
## L2 图标区相对卡左上角的起点偏移（含背板外扩）。
const ICON_ORIGIN: float = 4.0 * CARD_SCALE
## L2 图标区相对卡顶的下移量（名牌已移到底部，图标回到贴近顶边）。
const ICON_SLOT_TOP: float = 8.0 * CARD_SCALE
const ICON_BACKING_INSET: float = 4.0 * CARD_SCALE

## 基准字号（pt——经 [code]CombatUiFont.font_size_responsive[/code] 分档）。
const BASE_FONT_SIZE: int = 15

## === 视觉配色（集中定义——R-02 数据驱动条款）==============================

## 前排边框色（金色实线）。
const FRONT_BORDER_COLOR: Color = Color(0.91, 0.76, 0.35)
## 后排边框色（蓝色虚线）。
const BACK_BORDER_COLOR: Color = Color(0.45, 0.62, 0.85)
## 边框线宽。
const BORDER_WIDTH: float = 2.0
## 虚线段长/间隔（后排虚线边框）。
const DASH_LENGTH: float = 6.0
## L3 底部条不透明背板色。
const BOTTOM_BAR_BG: Color = Color(0.06, 0.06, 0.09, 0.92)
## HP 条底槽色。
const HP_TRACK_COLOR: Color = Color(0.16, 0.16, 0.20, 0.9)
## ATK 数字色（暖白——对比度 ≥4.5:1 on 遮罩）。
const ATK_COLOR: Color = Color(0.96, 0.94, 0.88)
## 头像缺失时的占位块色（stub 阶段头像未入库）。
const PORTRAIT_PLACEHOLDER: Color = Color(0.18, 0.20, 0.24)
## 名牌底衬色（半透明深色横条——立绘上放浅色字要垫一层）。
const NAME_PLATE_COLOR: Color = Color(0.05, 0.05, 0.08, 0.55)

## 空槽描边（L2 侧栏在 0 件时仍要露出「功法 / 法宝栏」——老板 2026-11-28 反馈
## 「角色卡还有法宝栏和功法栏，怎么没看到」：只有计数 > 0 才画，看着就像没有这两栏）。
const EMPTY_SLOT_COLOR: Color = Color(0.42, 0.46, 0.55, 0.55)
## 超出本境界绑定位上限的槽位（炼气只有 1 个功法位，后两格就画成这个颜色）。
const LOCKED_SLOT_COLOR: Color = Color(0.22, 0.23, 0.26, 0.45)

## 侧栏最少画几格（计数为 0 时画空槽，让玩家知道这两栏存在）。
const SIDE_MIN_SLOTS: int = 3
## 已行动遮罩色（story 003 AC-2——GDD「已行动角色：灰色遮罩」）。
const ACTED_OVERLAY_COLOR: Color = Color(0.5, 0.5, 0.52, 0.5)

## === 动画时长（GDD 公式 3 调优旋钮）=======================================

## HP 条平滑过渡时长（0.3s 线性——GDD 调优表 0.2~0.5 默认 0.3）。
const HP_TWEEN_SEC: float = 0.3
## 沙漏标记淡出时长（GDD 动画表 L611 前半句——待命→已就绪 0.3s；
## 文字通道推迟见 DEBT-CUI-003，角标部分归本 story）。
const BADGE_FADE_SEC: float = 0.3
