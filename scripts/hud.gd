class_name Hud
extends Control
## Minimal arcade HUD, immediate-mode drawn. Its real job is solving 3D
## verticality: brackets + chevrons tell you who is above you at a glance,
## and edge arrows cover everything the chase camera can't see.

var joust: JoustMatch
var _font: Font

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font

func _process(_delta: float) -> void:
	queue_redraw()

func _text(pos: Vector2, text: String, font_size: int, color: Color, align: int = HORIZONTAL_ALIGNMENT_CENTER, width: float = 600.0) -> void:
	var p := pos
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		p.x -= width / 2.0
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		p.x -= width
	draw_string_outline(_font, p, text, align, width, font_size, 6, Color(0, 0, 0, 0.85))
	draw_string(_font, p, text, align, width, font_size, color)

func _draw() -> void:
	if joust == null or joust.cam == null or size.x < 200.0 or size.y < 200.0:
		return
	var me: Rider = joust.riders.get(joust.local_id)
	_draw_markers(me)
	_draw_top_bar()
	_draw_messages(me)
	if joust.over:
		_draw_results()

# ------------------------------------------------------------ world markers

func _status_color(me: Rider, other: Rider) -> Color:
	if me == null:
		return Color.WHITE
	var dy := me.lance_y() - other.lance_y()
	if dy > Tuning.CLASH_LEVEL:
		return Tuning.TIP_ABOVE
	if dy < -Tuning.CLASH_LEVEL:
		return Tuning.TIP_BELOW
	return Tuning.TIP_LEVEL

func _draw_markers(me: Rider) -> void:
	var cam := joust.cam
	var screen := Rect2(Vector2.ZERO, size).grow(-48.0)
	var t := Time.get_ticks_msec() / 1000.0
	for r: Rider in joust.riders.values():
		if r == me or r.dead:
			continue
		var wp := r.get_global_transform_interpolated().origin + Vector3.UP * 1.4
		var dist := cam.global_position.distance_to(wp)
		var foe := me == null or joust.hostile(me, r)
		var col := _status_color(me, r) if foe else Color(0.7, 0.8, 1.0, 0.6)
		var sp := cam.unproject_position(wp)
		var behind := cam.is_position_behind(wp)
		if not behind and screen.has_point(sp):
			if dist > 55.0:
				continue
			var h := clampf(1000.0 / dist, 14.0, 80.0)
			_bracket(sp, h, col)
			if foe and me != null:
				var dy := me.lance_y() - r.lance_y()
				if dy < -Tuning.CLASH_LEVEL: # they are above me
					_chevron(sp + Vector2(0, -h - 10), Vector2.UP, 9.0, col)
				elif dy > Tuning.CLASH_LEVEL:
					_chevron(sp + Vector2(0, h + 10), Vector2.DOWN, 9.0, col)
				else:
					draw_line(sp + Vector2(-9, -h - 8), sp + Vector2(9, -h - 8), col, 3.0)
			if dist < 30.0:
				_text(sp + Vector2(0, h + 30), r.info.name, 13, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER, 200)
		elif foe and dist < 45.0:
			var edge := _edge_point(sp, behind)
			_arrow(edge[0], edge[1], 16.0, col)
			draw_circle(edge[0] - edge[1] * 22.0, 5.0, r.main_color)

	for e: Egg in joust.eggs.values():
		var mine := e.from_id == joust.local_id
		var wanted := me != null and joust.can_collect(me, e)
		if not mine and not wanted:
			continue
		var wp := e.get_global_transform_interpolated().origin
		var col := Color(1.0, 0.95, 0.6)
		if e.time_left < 2.0: # about to hatch: pulse hard
			col.a = 0.45 + 0.55 * absf(sin(t * 14.0))
		var sp := cam.unproject_position(wp)
		var behind := cam.is_position_behind(wp)
		if not behind and screen.has_point(sp):
			_egg_icon(sp + Vector2(0, -34), 8.0, col)
			_text(sp + Vector2(0, -50), "%.0f" % ceilf(maxf(e.time_left, 0.0)), 14, col, HORIZONTAL_ALIGNMENT_CENTER, 100)
		elif wanted:
			var edge := _edge_point(sp, behind)
			_arrow(edge[0], edge[1], 13.0, col)
			_egg_icon(edge[0] - edge[1] * 24.0, 7.0, col)

func _edge_point(sp: Vector2, behind: bool) -> Array:
	var centre := size / 2.0
	var dir := sp - centre
	if behind:
		dir = -dir
	if dir.length() < 1.0:
		dir = Vector2.DOWN
	var m := 44.0
	var k := minf((centre.x - m) / maxf(absf(dir.x), 0.001), (centre.y - m) / maxf(absf(dir.y), 0.001))
	return [centre + dir * k, dir.normalized()]

func _bracket(c: Vector2, h: float, col: Color) -> void:
	var l := h * 0.4
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner := c + Vector2(sx * h, sy * h)
			draw_line(corner, corner - Vector2(sx * l, 0), col, 2.5)
			draw_line(corner, corner - Vector2(0, sy * l), col, 2.5)

func _chevron(p: Vector2, dir: Vector2, s: float, col: Color) -> void:
	var side := Vector2(-dir.y, dir.x)
	for k in 2:
		var o := p + dir * (k * s * 0.8)
		draw_polyline(PackedVector2Array([o - side * s - dir * s * 0.6, o, o + side * s - dir * s * 0.6]), col, 3.0)

func _arrow(p: Vector2, dir: Vector2, s: float, col: Color) -> void:
	var side := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([p + dir * s, p - dir * s * 0.5 + side * s * 0.8, p - dir * s * 0.5 - side * s * 0.8]), col)

func _egg_icon(p: Vector2, s: float, col: Color) -> void:
	draw_rect(Rect2(p - Vector2(s * 0.6, s), Vector2(s * 1.2, s * 2.0)), col)
	draw_rect(Rect2(p - Vector2(s, s * 0.4), Vector2(s * 2.0, s * 1.2)), col)

# ------------------------------------------------------------------ top bar

func _draw_top_bar() -> void:
	var w := size.x
	draw_rect(Rect2(0, 0, w, 46), Color(0, 0, 0, 0.45))
	var mine: Variant = joust.board.get(joust.local_id)
	if mine != null:
		var col: Color = Tuning.COLORS[mine.color]
		_text(Vector2(16, 32), "%06d" % mine.score if joust.mode != JoustMatch.Mode.TEAM else "EGGS %d" % mine.eggs,
				24, col, HORIZONTAL_ALIGNMENT_LEFT)
		# Remaining mounts as little voxel birds.
		for i in maxi(mine.lives, 0):
			var o := Vector2(150 + i * 26, 14)
			draw_rect(Rect2(o + Vector2(0, 8), Vector2(14, 9)), col)
			draw_rect(Rect2(o + Vector2(12, 0), Vector2(4, 10)), col)
			draw_rect(Rect2(o + Vector2(3, 17), Vector2(2, 6)), Color(0.95, 0.62, 0.1))
			draw_rect(Rect2(o + Vector2(9, 17), Vector2(2, 6)), Color(0.95, 0.62, 0.1))

	var centre := ""
	match joust.mode:
		JoustMatch.Mode.COOP:
			centre = "WAVE %d" % joust.wave
		JoustMatch.Mode.TEAM:
			var tl := int(ceilf(joust.time_left))
			centre = "%d:%02d" % [tl / 60, tl % 60]
			_text(Vector2(w / 2 - 110, 32), "%s %d" % [Tuning.TEAM_NAMES[0], joust.team_eggs(0)], 24, Tuning.TEAM_COLORS[0], HORIZONTAL_ALIGNMENT_RIGHT, 200)
			_text(Vector2(w / 2 + 110, 32), "%d %s" % [joust.team_eggs(1), Tuning.TEAM_NAMES[1]], 24, Tuning.TEAM_COLORS[1], HORIZONTAL_ALIGNMENT_LEFT, 200)
		_:
			var tl := int(ceilf(joust.time_left))
			centre = "%d:%02d" % [tl / 60, tl % 60]
	_text(Vector2(w / 2, 33), centre, 26, Color.WHITE)

	# Compact scoreboard, top right.
	var rows: Array = joust.board.values()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	var y := 66.0
	for b: Dictionary in rows:
		var col: Color = Tuning.TEAM_COLORS[b.team] if joust.mode == JoustMatch.Mode.TEAM else Tuning.COLORS[b.color]
		if b.lives == 0:
			col = col.darkened(0.6)
		draw_rect(Rect2(w - 210, y - 12, 12, 12), col)
		_text(Vector2(w - 190, y), b.name, 14, Color(1, 1, 1, 0.9), HORIZONTAL_ALIGNMENT_LEFT, 120)
		_text(Vector2(w - 14, y), str(b.score), 14, Color(1, 1, 1, 0.9), HORIZONTAL_ALIGNMENT_RIGHT, 70)
		y += 20.0

	y = size.y - 24.0
	for line: Array in joust.feed:
		_text(Vector2(16, y), line[0], 14, Color(1, 1, 1, clampf(line[1], 0.0, 1.0)), HORIZONTAL_ALIGNMENT_LEFT)
		y -= 20.0

# ----------------------------------------------------------------- messages

func _draw_messages(me: Rider) -> void:
	var c := size / 2.0
	if joust.banner_t > 0.0:
		_text(c + Vector2(0, -120), joust.banner, 64, Color(1.0, 0.85, 0.2, clampf(joust.banner_t, 0.0, 1.0)), HORIZONTAL_ALIGNMENT_CENTER, 1000)
	if joust.over:
		return
	if me != null:
		if me.grabbed:
			_text(c + Vector2(0, 150), "GRABBED!  MASH FLAP!", 34, Tuning.TIP_BELOW, HORIZONTAL_ALIGNMENT_CENTER, 800)
		elif joust.age < 9.0:
			_text(Vector2(c.x, size.y - 60), "A / D  bank      W / S  speed      SPACE  flap      -      the HIGHER lance wins",
					16, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER, 1000)
		return
	var mine: Variant = joust.board.get(joust.local_id)
	if mine == null:
		return
	for e: Egg in joust.eggs.values():
		if e.from_id == joust.local_id:
			_text(c + Vector2(0, 130), "UNSEATED!", 40, Tuning.TIP_BELOW)
			_text(c + Vector2(0, 170), "You hatch back in %.1f s  -  unless a rival takes your egg" % maxf(e.time_left, 0.0), 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 900)
			return
	if mine.lives == 0:
		_text(c + Vector2(0, 150), "OUT OF MOUNTS  -  spectating", 26, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 800)
	elif joust.age > 1.5:
		_text(c + Vector2(0, 150), "Fresh mount incoming...", 24, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 800)

func _draw_results() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.6))
	var c := size / 2.0
	_text(Vector2(c.x, 150), joust.results.get("title", ""), 56, Color(1.0, 0.85, 0.2), HORIZONTAL_ALIGNMENT_CENTER, 1100)
	var rows: Array = joust.board.values()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	var y := 230.0
	_text(Vector2(c.x, y), "%-16s %8s %6s %6s" % ["KNIGHT", "SCORE", "KOs", "EGGS"], 18, Color(1, 1, 1, 0.6), HORIZONTAL_ALIGNMENT_CENTER, 700)
	for b: Dictionary in rows:
		y += 32.0
		var col: Color = Tuning.TEAM_COLORS[b.team] if joust.mode == JoustMatch.Mode.TEAM else Tuning.COLORS[b.color]
		_text(Vector2(c.x - 180, y), b.name, 22, col, HORIZONTAL_ALIGNMENT_LEFT, 240)
		_text(Vector2(c.x + 60, y), str(b.score), 22, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 120)
		_text(Vector2(c.x + 140, y), str(b.kills), 22, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 80)
		_text(Vector2(c.x + 220, y), str(b.eggs), 22, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 80)
	_text(Vector2(c.x, size.y - 60), "Returning to lobby...", 18, Color(1, 1, 1, 0.7))
