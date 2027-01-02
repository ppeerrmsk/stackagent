extends RefCounted
## 界面的公共规则：字体、字号、颜色、对齐、动效。说明见 docs/design/ui-guidelines.md。
## 所有界面只从这里取字体、颜色和时长，不自己写数值。不含任何游戏规则。

# ---- 颜色：黑、白、荧光黄。黑分三层深浅，越靠近玩家越亮。----
const BLACK := Color("1b1b1d")     # 白底、黄底上的字；黄色东西外面包的那一圈
const WHITE := Color("ffffff")
const YELLOW := Color("e4ff00")
const PAGE := Color("0a0a0b")      # 桌面、菜单的底
const BOARD := Color("19191b")     # 桌面上的一块区域
const TILE := Color("2d2d31")      # 面板；桌面上你的卡
const STAFF := Color("cbcfd6")     # 你组织里不知情的人手：在外面的白和你的黑之间
const SHADE := Color(0, 0, 0, 0.5)    # 拿起来的卡底下那一块
const DIM := 0.62                  # 次要文字 = 同一个颜色降低不透明度，只有这一档
const OFF := 0.4                   # 现在用不了的东西
const DIM_LIGHT := 0.85            # 同样两档，放在白卡、黄卡上的：黑字变淡会化进白底里，要深得多
const OFF_LIGHT := 0.66

# ---- 卡的种类：每类一个颜色，用在卡顶上那一条、图标和说明面板里的类名。只有稀有的卡有渐变。色条上的字一律用 BLACK。----
const KIND := {
	"resource": Color("33b864"), "equipment": Color("bccbda"), "facility": Color("ff8a2b"), "asset": Color("17bdb5"),
	"individual": Color("4a9dff"), "organization": Color("9c74ff"), "right": Color("cfae86"), "intel": Color("ff9ad5"),
	"practice": Color("d34fcb"), "event": Color("ff4f4f"),      # 事态 = 不处理要出事的，只有它是红的
	"chance": Color("ffc21a"),                                   # 机会 = 送上门的好事，不理没有代价。偏金，离荧光黄远一点
	"fund": Color("4a934a"),                                     # 钱 = 深绿，和一大片资源分开
	"target": Color("20d0ff"),                                   # 可下手 = 你查出来的、能派人去动的东西。亮青，和送上门的「机会」分开
}
const SAFE := Color("3dff7a")       # 警戒的卡，你手上拿着的绕得过：条纹从红变成它。比红亮得多，分不清红绿的人也看得出变了
const TRACED := Color("a9f0b4")     # 被追踪的现金 = 浅绿：对谁都花不了，要洗
## 桌上一片地方出了大事，那一片染成什么颜色。kill 没了，abduct 被带走，hold 扣着，purge 清洗，blast 炸了，raid 强夺，org 整家归你，found 查到事务所
const ACT := {"kill": Color("ff4f4f"), "found": Color("ff4f4f"), "abduct": Color("d34fcb"), "hold": Color("d34fcb"), "purge": Color("ffffff"),
	"blast": Color("ff8a2b"), "raid": Color("ff8a2b"), "org": Color("9c74ff"),
	"boom": Color("ffc21a"), "flop": Color("8c8c93")}      # 热点：中了、落空
## 十件热点各有一个颜色，只用在它那一栏的框、画面和横幅上。卡本身还是「机会」的金色
const BUZZ := {"crypto": Color("2fe0a0"), "fight": Color("ff7a3d"), "wreck": Color("4a8dff"), "hoard": Color("d09a5c"), "safe": Color("a9bccd"),
	"scandal": Color("ff5fa8"), "bounty": Color("20d0ff"), "insider": Color("a07cff"), "debris": Color("ff9f6b"), "relief": Color("8fe3b0"),
	"convoy": Color("ffd23f"), "turf": Color("ff4f4f"), "break": Color("c8f04a")}
const ACT_R := 210.0                # 染色的那一片比卡往外多多少
const TIDE := 0.32                  # 热点卡涨上来的那层颜色有多浓
const WARN_W := 7.0                 # 警告条纹：一圈有多宽
const WARN_STEP := 9.0              # 一道斜纹有多宽
const KIND_SAME := {"place": "facility", "holding": "asset", "cause": "right", "captive": "practice"}      # 主张用棕米：它不是组织，不和组织同色      # 地点是场所
const KIND_NONE := Color("8c8c93")                                  # 扣着的牌：还不知道是哪一类
const RARE := {      # 稀有卡的渐变变到哪个颜色：和类的颜色反差大、都偏冷，离荧光黄远
	"resource": Color("3fd8f0"), "equipment": Color("c084ff"), "facility": Color("ff6fc8"), "asset": Color("8f94ff"),
	"individual": Color("c98aff"), "organization": Color("ff86c8"), "right": Color("ff7fa6"), "intel": Color("a98bff"),
	"practice": Color("ff9a6b"), "event": Color("ff9ad0"), "chance": Color("ff8fa8"), "fund": Color("6cc8ff"),
	"target": Color("ff7a5c"),
}
const TINT := {true: 0.5, false: 0.5}        # 稀有卡的卡身最上面那层颜色有多浓：黑卡、白卡
const TINT_H := 58.0               # 往下多少像素淡完

# ---- 字号：只有这几档 ----
const F_HERO := 132
const F_TITLE := 28
const F_HEAD := 16
const F_BODY := 13
const F_NOTE := 11
const FAR_ZOOM := 0.55             # 镜头拉得比这更远：卡只画颜色和名字，名字用 F_HEAD，折行写全
const FARTHEST_ZOOM := 0.42        # 再远：名字用 F_TITLE
const MIN_ZOOM := 0.3              # 最远能拉到这儿

# ---- 画面 ----
const VIEW := Vector2(1600, 900)      # 设计尺寸，和 project.godot 里的一致。窗口更宽或更高时画面只会比它大，靠右的东西要贴右边，不能按它写死

# ---- 间距 ----
const EDGE := 16.0                 # 到屏幕边
const PAD := 16.0                  # 面板内边距
const GAP := 8.0                   # 面板之间
const COL := 272.0                 # 左右两栏的宽度
const INNER := COL - PAD * 2.0
const BAR_H := 68.0                # 右上角工具栏的高度
const R_TILE := 16
const R_CARD := 10
const R_CHIP := 4

# ---- 动效时长（秒）----
const T_IN := 0.26
const T_OUT := 0.12
const T_HOVER := 0.12
const T_FLASH := 0.32
const T_STAGGER := 0.045
const T_FOLD := 0.22               # 卡收进别的东西里、从里面出来
const T_GONE := 0.3                # 卡没了
const T_FLIP := 0.28               # 翻面
const T_STRIKE := 0.7              # 特工换名字：旧名字划掉要多久，划完翻面
const T_NAMED := 3.2               # 从开始划掉到新名字的小牌收走
const T_ACT := 1.5                 # 出了大事：那一片亮起来到暗下去
const T_BUZZ := 5.0                # 热点来了、收场了：画面顶上的横幅停多久
const T_FINISH := 1.7              # 热点收场：框里的画面演多久
const BUZZ_NEAR := 10.0            # 热点刚来的这么多秒、快收场的这么多秒，画面边上有箭头指着
const RAID_NEAR := 10.0            # 来人离动手只剩这么多秒：箭头闪得快一倍，画面四边发红
const T_SIFT := 0.35               # 鼠标在别人的卡上停这么久，你这边出不上力的卡才暗下去：路过不算
const SIFT := 0.6                  # 暗下去的那些卡盖多浓的一层底色
const T_CUT := 0.9                # 被除掉、被毁掉的卡怎么没的
const T_TRAIL := 1.2               # 飞得远的卡身后留的线多久淡完
const T_BLINK := 0.9               # 教学的框闪一下
const T_WALK := 2.4                # 排查的人走过去，地上那串脚印多久淡完
const WALK_STEP := 34.0            # 脚印隔多远一个
const T_JAM := 1.8                 # 干扰圈：一道波从中心推到边上要多久
const JAM_TICK := 0.09             # 干扰圈：边上的抖动和圈里的杂波多久换一次
const LINE_FLOW := 70.0            # 线上会走的东西（查得快的箭头、黑客吸走的小块）一秒走多远
const LINE_GAP := 30.0             # 它们隔多远一个
const AIM_WIDE := 3.0              # 狙击手的准星：刚来时是 SCAN_R 的几倍大，查完缩到 SCAN_R
const JAM_WAVE := 7.0               # 被干扰的追查线：电波起伏多高
const JAM_DARK := 0.45              # 被干扰的追查线：红色压暗多少
const JAM_CELL := 8.0               # 被干扰的追查线：线上的小方格多大
const SCAN_R := 26.0               # 排查的人卡上那圈扫着的光比卡往外多多少
const TRAIL_MIN := 220.0           # 飞得比这远才留线
const LIFT := 0.05                 # 拿起来的卡放大多少
const LIFT_Y := 6.0                # 拿起来的卡抬高多少

const FONT_FILES := {
	false: ["res://ui/fonts/inter-regular.woff2", "res://ui/fonts/source-han-sans-sc-regular.otf"],
	true: ["res://ui/fonts/inter-bold.woff2", "res://ui/fonts/source-han-sans-sc-bold.otf"],
}

static var _fonts := {}
static var _boxes := {}
static var _bears := {}
static var _glow: GradientTexture2D = null
static var base := Transform2D.IDENTITY      # 正在画的东西整体的缩放和位移（抓起、翻面、飞进飞出）


# ---------------------------------------------------------------- 字体

## 英文和数字用 Inter，中文落到思源黑体。只有常规和粗体两种字重。
static func font(bold := false) -> Font:
	if not _fonts.has(bold):
		var latin := _load_font(FONT_FILES[bold][0])
		var han := _load_font(FONT_FILES[bold][1])
		latin.fallbacks = [han]
		_fonts[bold] = latin
	return _fonts[bold]


## 工程没导入过时直接读字体文件，这样命令行第一次运行也能用。
static func _load_font(path: String) -> FontFile:
	var f: FontFile = null
	if ResourceLoader.exists(path):
		f = load(path)
	if f == null:
		f = FontFile.new()
		f.load_dynamic_font(path)
	return f


## 第一个字左边自带的空白。排版时减掉它，大字和小字的笔画才真正落在同一条线上。
static func bearing(text: String, size: int, bold: bool) -> float:
	if text == "":
		return 0.0
	var key := "%s%d%s" % [text[0], size, bold]
	if not _bears.has(key):
		var line := TextLine.new()
		line.add_string(text[0], font(bold), size)
		_bears[key] = glyph_left(line.get_rid())
	return _bears[key]


static func glyph_left(shaped: RID) -> float:
	var ts := TextServerManager.get_primary_interface()
	var glyphs := ts.shaped_text_get_glyphs(shaped)
	if glyphs.is_empty() or not (glyphs[0].font_rid as RID).is_valid():
		return 0.0
	return ts.font_get_glyph_offset(glyphs[0].font_rid, Vector2i(glyphs[0].font_size, 0), glyphs[0].index).x + 1.0      # 引擎给每个字多留了 1 像素的边


static func width(text: String, size: int, bold := false) -> float:
	return font(bold).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## 接下来画的东西都以 center 为中心缩放 k、再挪 shift。画完一定要 unpose。
static func pose(ci: CanvasItem, center: Vector2, k: Vector2, shift := Vector2.ZERO) -> void:
	k = Vector2(maxf(k.x, 0.02), maxf(k.y, 0.02))
	base = Transform2D(0.0, k, 0.0, center + shift - center * k)
	ci.draw_set_transform_matrix(base)


static func unpose(ci: CanvasItem) -> void:
	base = Transform2D.IDENTITY
	ci.draw_set_transform_matrix(base)


## 在画布上写一行字：pos 是第一笔的左边缘和基线。zoom 是镜头缩放。
## 按缩放后的像素取整字号、落在整像素上，缩小以后也不糊。
static func write(ci: CanvasItem, pos: Vector2, text: String, size: int, bold: bool, color: Color, zoom := 1.0) -> void:
	if text == "" or color.a <= 0.0:
		return
	var posed := base != Transform2D.IDENTITY
	if posed:
		zoom *= base.y.y
	var px := maxi(1 if posed else 6, roundi(size * zoom))
	var at := pos.round()
	if zoom != 1.0:
		var t := ci.get_viewport_transform() * base
		at = t.affine_inverse() * (t * pos).round()
	ci.draw_set_transform_matrix(base * Transform2D(0.0, Vector2.ONE / zoom, 0.0, at - Vector2(bearing(text, px, bold) / zoom, 0.0)))
	ci.draw_string(font(bold), Vector2.ZERO, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)
	ci.draw_set_transform_matrix(base)


# ---------------------------------------------------------------- 形状

static func box(color: Color, radius := R_CARD) -> StyleBoxFlat:
	var key := [color, radius]
	if not _boxes.has(key):
		if _boxes.size() > 400:      # 渐隐的颜色会不断产生新的样式
			_boxes.clear()
		var sb := StyleBoxFlat.new()
		sb.bg_color = color
		sb.set_corner_radius_all(radius)
		_boxes[key] = sb
	return _boxes[key]


static func fill(ci: CanvasItem, r: Rect2, color: Color, radius := R_CARD) -> void:
	if r.size.x > 0.5 and r.size.y > 0.5:
		ci.draw_style_box(box(color, radius), r)


static func kind(k: String) -> Color:
	return KIND.get(KIND_SAME.get(k, k), KIND_NONE)


## 稀有的卡，色条从类的颜色渐变到哪儿。
static func rare(k: String) -> Color:
	return RARE[KIND_SAME.get(k, k)]


## 卡上次要的字、现在用不了的字有多浓。
static func dim(on_dark: bool) -> float:
	return DIM if on_dark else DIM_LIGHT


static func off(on_dark: bool) -> float:
	return OFF if on_dark else OFF_LIGHT


## 图标的颜色：黑卡上就是这一类的颜色，白卡上压暗，保证看得清。
static func kind_ink(k: String, on_dark: bool) -> Color:
	var c := kind(k)
	return c if on_dark else Color.from_ok_hsl(c.ok_hsl_h, c.ok_hsl_s, 0.36)


## 从左边的 a 渐变到右边的 b，不带圆角。sink = 同时往下淡到没有。
static func fade(ci: CanvasItem, r: Rect2, a: Color, b: Color, sink := false) -> void:
	if r.size.x <= 0.5 or r.size.y <= 0.5:
		return
	ci.draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([a, b, Color(b, 0.0) if sink else b, Color(a, 0.0) if sink else a]))


## 卡顶上渐变的一条：两头是纯色，中间渐变。full = 完全拉开时有多宽。
static func cap_fade(ci: CanvasItem, r: Rect2, a: Color, b: Color, full: float) -> void:
	if r.size.x < full - 0.5:      # 还在拉开：先用纯色
		cap(ci, r, a)
		return
	var side := Vector2(R_CARD * 2.0, R_CARD + 2.0)      # 只有上面的圆角用它画，往下都是直边，底边才齐
	cap(ci, Rect2(r.position, side), a)
	cap(ci, Rect2(Vector2(r.end.x - side.x, r.position.y), side), b)
	fade(ci, r.grow_individual(-R_CARD, 0, -R_CARD, 0), a, b)
	var low := Vector2(R_CARD, r.size.y - R_CARD)
	fade(ci, Rect2(r.position + Vector2(0, R_CARD), low), a, a)
	fade(ci, Rect2(r.end - low, low), b, b)


## 卡的右边一列整个染上颜色，和卡顶那一条连成一片：从 a 渐变到 b，右下角跟着卡是圆的。r 从色条下面开始
static func flood(ci: CanvasItem, r: Rect2, a: Color, b: Color) -> void:
	var c := float(R_CARD)
	fill(ci, Rect2(r.end - Vector2(c, c) * 2.0, Vector2(c, c) * 2.0), b)
	fade(ci, r.grow_individual(0, 0, -c, 0), a, b)
	ci.draw_rect(Rect2(r.end.x - c, r.position.y, c, r.size.y - c), b)


## 卡顶上的一条：只有上面两个角是圆的。
static func cap(ci: CanvasItem, r: Rect2, color: Color, radius := R_CARD) -> void:
	if r.size.x <= 0.5:
		return
	var key := [color, radius, "cap"]
	if not _boxes.has(key):
		var sb := StyleBoxFlat.new()
		sb.bg_color = color
		sb.corner_radius_top_left = radius
		sb.corner_radius_top_right = radius
		_boxes[key] = sb
	ci.draw_style_box(_boxes[key], r)


## 空心框：离目标 gap 远、粗 w。只用来表示“选中 / 能放在这里”。
static func ring(ci: CanvasItem, r: Rect2, color: Color, gap := 3.0, w := 2.0, radius := R_CARD) -> void:
	var key := [color, gap, w, radius]
	if not _boxes.has(key):
		if _boxes.size() > 400:
			_boxes.clear()
		var sb := StyleBoxFlat.new()
		sb.draw_center = false
		sb.border_color = color
		sb.set_border_width_all(maxi(1, roundi(w)))
		sb.set_corner_radius_all(radius + roundi(gap + w))
		_boxes[key] = sb
	ci.draw_style_box(_boxes[key], r.grow(gap + w))


## 一片地方染上颜色：中间浓，往外淡到没有。只用在“这里正要出事、刚出了事”。
static func glow(ci: CanvasItem, r: Rect2, color: Color) -> void:
	if color.a <= 0.005:
		return
	if _glow == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
		g.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.0)])
		_glow = GradientTexture2D.new()
		_glow.gradient = g
		_glow.width = 256
		_glow.height = 256
		_glow.fill = GradientTexture2D.FILL_RADIAL
		_glow.fill_from = Vector2(0.5, 0.5)
		_glow.fill_to = Vector2(1.0, 0.5)
	ci.draw_texture_rect(_glow, r, false, color)


## 警告条纹：沿着 r 的四边画一圈斜纹，a、b 两色相间。警戒的卡、暴露的卡用它：这张卡被盯着。
static func hazard(ci: CanvasItem, r: Rect2, a: Color, b: Color) -> void:
	var w := WARN_W
	var bands := [Rect2(r.position, Vector2(r.size.x, w)), Rect2(r.position.x, r.end.y - w, r.size.x, w),
		Rect2(r.position.x, r.position.y + w, w, r.size.y - w * 2.0), Rect2(r.end.x - w, r.position.y + w, w, r.size.y - w * 2.0)]
	for i in bands.size():
		var band: Rect2 = bands[i]
		ci.draw_rect(band, a)
		var flat := i < 2
		var along := band.size.x if flat else band.size.y
		var k := 0
		var at := -w
		while at < along:
			if k % 2 == 0:
				var pts := PackedVector2Array()
				for q in [Vector2(at + w, 0), Vector2(at + w + WARN_STEP, 0), Vector2(at + WARN_STEP, w), Vector2(at, w)]:
					var u := clampf(q.x, 0.0, along)
					pts.append(band.position + (Vector2(u, q.y) if flat else Vector2(q.y, u)))
				if absf(pts[1].x - pts[0].x) + absf(pts[1].y - pts[0].y) > 0.5 or absf(pts[2].x - pts[3].x) + absf(pts[2].y - pts[3].y) > 0.5:
					ci.draw_colored_polygon(pts, b)
			at += WARN_STEP
			k += 1


## 黄色的框：外面包一圈黑，压在白卡上也看得清。
static func ring_yellow(ci: CanvasItem, r: Rect2, gap := 1.0, a := 1.0) -> void:
	ring(ci, r, Color(BLACK, a), gap, 6.0)
	ring(ci, r, Color(YELLOW, a), gap + 1.0, 4.0)


## 教学的框现在有多亮：亮一阵、暗一阵。所有的框同时闪
static func blink(t: float) -> float:
	return snappedf(0.15 + 0.85 * clampf(1.6 * cos(t / T_BLINK * TAU) + 0.6, 0.0, 1.0), 0.05)


# ---------------------------------------------------------------- 动效曲线

## 起步很快、收尾很稳，不回弹。
static func ease_out(t: float) -> float:
	return 1.0 if t >= 1.0 else 1.0 - pow(2.0, -10.0 * maxf(t, 0.0))


## 文字出现时闪一下再稳住，像屏幕通电。
static func flicker(t: float) -> float:
	if t < 0.15:
		return 0.0
	if t < 0.35:
		return 1.0
	return 0.25 if t < 0.55 else 1.0
