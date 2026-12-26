class_name HUD
extends Control
## Full combat HUD: crosshair, lead, brackets, radar, bars, warnings, comms, tac-map.

var player: PlayerShip
var battle: Node
var show_tacmap := false
const SCAN_RANGES := [750.,1500.,3000.,6000.,12000.,24000.]
var range_index := 2
var _hitmarker_t := 0.0
var _hit_shield := false
var _hit_surface := false
var _comms: Array = []              # [{text, speaker, t}]
var _objective := ""
var _objective_sub := ""
var _kill_feed: Array = []
var _warn_blink := 0.0
var _obj_marker_pos := Vector3.INF
var score := 0

var _dmg_t := 0.0
var _damage_pos := Vector3.ZERO
var _feedback_t := 0.0
var _feedback_text := ""
var _ui_scale := 1.0
const INK := Color(0.018, 0.034, 0.060, 0.90)
const TEXT := Color(0.89, 0.95, 0.98)
const HOSTILE := Color(1.0, 0.43, 0.32)


func setup(p: PlayerShip, b: Node) -> void:
	player = p
	battle = b
	# ALWAYS: the HUD must keep redrawing while paused, otherwise a stale
	# HUD frame stays plastered over photo mode
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	battle.projectiles.player_hit_confirmed.connect(_on_hit_confirmed)
	battle.projectiles.player_surface_hit.connect(_on_surface_hit)
	player.damaged.connect(func(_amt, hit_pos, was_shield):
		_damage_pos = hit_pos
		_dmg_t = 0.35 if was_shield else 0.65
		AudioMgr.play_ui("hv_shield" if was_shield else "hv_armor", -9.0))

func _on_hit_confirmed(_t: Node, was_shield: bool) -> void:
	_hitmarker_t = 0.22
	_hit_shield = was_shield
	_hit_surface = false
	AudioMgr.play_ui("hitmarker", -10.0)

func _on_surface_hit(_t: Node, kind: String) -> void:
	_hitmarker_t = 0.16
	_hit_shield = false
	_hit_surface = true
	AudioMgr.play_ui("hitmarker", -15.0, 0.82 if kind == "rock" else 0.92)

func comms(speaker: String, text: String) -> void:
	_comms.append({"speaker": speaker, "text": text, "t": 7.0})
	if _comms.size() > 4:
		_comms.pop_front()
	AudioMgr.play_ui("radio")
	AudioMgr.duck_music(2.5)

func set_objective(main: String, sub := "", marker := Vector3.INF) -> void:
	_objective = main
	_objective_sub = sub
	_obj_marker_pos = marker

func confirm_kill(points: int, streak: int) -> void:
	_feedback_text = "TARGET DESTROYED   +%d" % points
	if streak > 1:
		_feedback_text += "   /   CHAIN %d" % streak
	_feedback_t = 1.8
	AudioMgr.play_ui("ui_ready", -8.0, 1.0 + minf(streak, 5) * 0.04)

func kill_feed(text: String) -> void:
	_kill_feed.append({"text": text, "t": 5.0})
	if _kill_feed.size() > 5:
		_kill_feed.pop_front()

func _process(delta: float) -> void:
	# hard-pin to the full viewport; anchors under a bare CanvasLayer proved unreliable
	var vr := get_viewport_rect().size
	if size != vr:
		position = Vector2.ZERO
		size = vr
	if get_tree().paused:
		queue_redraw()
		return
	_feedback_t = maxf(0.0, _feedback_t - delta)
	_hitmarker_t -= delta
	_dmg_t = maxf(0.0, _dmg_t - delta)
	_warn_blink += delta * 6.0
	for c in _comms:
		c.t -= delta
	_comms = _comms.filter(func(c): return c.t > 0.0)
	for k in _kill_feed:
		k.t -= delta
	_kill_feed = _kill_feed.filter(func(k): return k.t > 0.0)
	if Input.is_action_just_pressed("tactical_map") and not get_tree().paused:
		show_tacmap = not show_tacmap
		AudioMgr.play_ui("ui_click")
	queue_redraw()

func _cam() -> Camera3D:
	return get_viewport().get_camera_3d()

func _draw() -> void:
	if player == null or not is_instance_valid(player) or not player.alive:
		return
	if player.cam_rig and player.cam_rig.mode == CameraRig.Mode.PHOTO:
		return
	var vp := size
	var f := Styles.title_font()
	var bf := Styles.body_font()
	if show_tacmap:
		_draw_tacmap(vp, f, bf)
		return
	# damage vignette: red edge flash on hull hits, steady pulse when critical
	var vig := clampf(_dmg_t * 1.6, 0.0, 0.85)
	if player.hull_frac() < 0.3:
		vig = maxf(vig, 0.25 + 0.15 * sin(_warn_blink * 0.8))
	vig *= float(Game.settings.flash_intensity)
	if vig > 0.01:
		for i in 3:
			var inset := 4.0 + i * 14.0
			draw_rect(Rect2(Vector2(inset, inset), vp - Vector2(inset * 2, inset * 2)),
				Color(0.9, 0.05, 0.02, vig * (0.22 - 0.06 * i)), false, 16.0)
	_draw_crosshair(vp)
	_draw_ftl(vp, f, bf)
	_draw_target_elements(vp, f, bf)
	_draw_offscreen_and_markers(vp)
	_draw_relay(vp, bf)
	_draw_warnings(vp, f)
	if _feedback_t > 0.0:
		var a := minf(_feedback_t * 2.0, 1.0)
		_centered(f, _feedback_text, vp, vp.y * 0.40, 15, Color(1.0, 0.75, 0.40, a))
	# Instrument scaling is independent from 3D projection and aim markers.
	_ui_scale = clampf(float(Game.settings.hud_scale), 0.85, minf(1.3, vp.x / 1100.0))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * _ui_scale)
	var uvp := vp / _ui_scale
	var seated: bool = player.cam_rig and player.cam_rig.mode == CameraRig.Mode.COCKPIT
	if not seated:
		_draw_bars(uvp, f, bf)
		_draw_radar(uvp)
	_draw_comms(uvp, f, bf)
	_draw_objective(uvp, f, bf)
	_draw_target_card(uvp, f, bf)
	_draw_killfeed(uvp, bf)
	if not seated: _draw_hints(uvp, bf)
	draw_set_transform(Vector2.ZERO)

func _draw_relay(vp: Vector2, font: Font) -> void:
	if not is_instance_valid(battle.relay) or battle.relay.traversed:
		return
	var relay: NavigationRelay = battle.relay
	var camera: Camera3D = player.cam_rig.cam
	var distance := player.global_position.distance_to(relay.global_position)
	if distance > 2800 or distance < 120 or camera.is_position_behind(relay.global_position):
		return
	var at := camera.unproject_position(relay.global_position)
	if not Rect2(Vector2(370, 160), vp - Vector2(740, 410)).has_point(at):
		return
	var col := Color(1.0, 0.75, 0.42, 0.88)
	draw_arc(at, 17, PI * 0.15, PI * 0.85, 14, col, 1.3, true)
	draw_string(font, at + Vector2(-78, 42), "RELAY 07  /  %d M" % roundi(distance), HORIZONTAL_ALIGNMENT_CENTER, 156, 12, col)
	draw_string(font, at + Vector2(-78, 58), "FLY THROUGH  +150", HORIZONTAL_ALIGNMENT_CENTER, 156, 10, Styles.DIM)

# ------------------------------------------------------------- crosshair
func _draw_crosshair(vp: Vector2) -> void:
	var c := player.crosshair_screen_pos()
	var col := Styles.CYAN
	if player.overheated:
		col = Styles.RED
	# the reticle opens with recoil bloom, so the Scatter Repeater's growing cone
	# is something you can see rather than something you infer from misses
	var bloom: float = player.weapons.last_spread_mult if player.weapons else 1.0
	var r := 14.0 * bloom
	draw_arc(c, r, 0, TAU, 32, col, 1.5, true)
	for a in [0.0, PI * 0.5, PI, PI * 1.5]:
		var d := Vector2(cos(a), sin(a))
		draw_line(c + d * (r + 4.0), c + d * (r + 12.0), col, 1.5, true)
	# boresight dot at screen center
	draw_circle(vp * 0.5, 2.0, Color(col.r, col.g, col.b, 0.5))
	# hit marker
	if _hitmarker_t > 0.0:
		var hc := Color(0.72, 0.68, 0.60) if _hit_surface \
			else (Styles.CYAN if _hit_shield else Styles.ORANGE)
		for a in [PI * 0.25, PI * 0.75, PI * 1.25, PI * 1.75]:
			var d := Vector2(cos(a), sin(a))
			draw_line(c + d * 8.0, c + d * 16.0, hc, 2.0, true)

# ------------------------------------------------------------- FTL drive
## Charge ring around the reticle while spooling, a banner while cruising, and a
## quiet availability prompt otherwise. Everything here is drawn only when the
## drive is actually fitted, so a 1.1-configuration HUD is unchanged.
func _draw_ftl(vp: Vector2, f: Font, bf: Font) -> void:
	var d: FTLDrive = player.ftl
	if d == null:
		return
	var c := vp * 0.5
	match d.phase:
		FTLDrive.Phase.SPOOL:
			var rr := 46.0 - 12.0 * d.charge
			draw_arc(c, rr, -PI / 2.0, -PI / 2.0 + TAU * d.charge, 48,
				Color(0.55, 0.85, 1.0, 0.9), 3.0, true)
			draw_arc(c, rr, 0, TAU, 48, Color(0.3, 0.55, 0.8, 0.22), 1.2, true)
			_centered(f, d.status_text(), vp, vp.y * 0.62, 17, Color(0.6, 0.88, 1.0))
		FTLDrive.Phase.BREACH, FTLDrive.Phase.CRUISE:
			_centered(f, "▶ LIGHTSPEED", vp, vp.y * 0.20, 22, Color(0.75, 0.92, 1.0))
			_centered(bf, "weapons offline — release to fall back", vp,
				vp.y * 0.20 + 24.0, 13, Styles.DIM)
		FTLDrive.Phase.FALLBACK:
			_centered(f, "FALLBACK", vp, vp.y * 0.20, 18, Styles.ORANGE)

func _centered(font: Font, text: String, vp: Vector2, y: float, sz: int, col: Color) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	_text(font,Vector2((vp.x-w)*.5,y),text,sz,w+3.,col)

# ------------------------------------------------------------- target UI
func _draw_target_elements(vp: Vector2, f: Font, bf: Font) -> void:
	var cam := _cam()
	if cam == null:
		return
	var t := player.target
	if t == null or not is_instance_valid(t):
		return
	var tpos: Vector3 = t.global_position
	if cam.is_position_behind(tpos):
		return
	var sp := cam.unproject_position(tpos)
	var dist := player.global_position.distance_to(tpos)
	var bracket := clampf(2200.0 / maxf(dist, 10.0), 14.0, 46.0)
	if "radar_size" in t:
		bracket *= clampf(t.radar_size * 0.6 + 0.4, 1.0, 4.0)
	var col := HOSTILE if _hostile(t) else Styles.GREEN
	# corner brackets
	for sxy: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var corner: Vector2 = sp + sxy * bracket
		draw_line(corner, corner - Vector2(sxy.x, 0) * bracket * 0.45, col, 1.6, true)
		draw_line(corner, corner - Vector2(0, sxy.y) * bracket * 0.45, col, 1.6, true)
	# Keep only range beside the world bracket; telemetry has a stable card.
	var vel: Vector3 = t.get_velocity() if t.has_method("get_velocity") else Vector3.ZERO
	if sp.x > 30 and sp.x < vp.x - 100 and sp.y > 70 and sp.y < vp.y - 230:
		draw_string(bf, sp + Vector2(bracket + 8, 4), "%.0f m" % dist,
			HORIZONTAL_ALIGNMENT_LEFT, 90, 13, TEXT)
	# --- mathematical lead indicator ---
	var w_speed := player.weapons.current_speed()
	if w_speed < 50000.0 and dist < player.weapons.current_range() * 1.4:
		var tacc: Vector3 = t.accel_estimate if "accel_estimate" in t else Vector3.ZERO
		var lead := Projectiles.lead_point(player.global_position, player.linear_velocity,
			tpos, vel, tacc, w_speed)
		if not cam.is_position_behind(lead):
			var lp := cam.unproject_position(lead)
			draw_arc(lp, 7.0, 0, TAU, 20, Styles.ORANGE, 1.8, true)
			draw_circle(lp, 1.6, Styles.ORANGE)
			var cx := player.crosshair_screen_pos()
			if cx.distance_to(lp) < 26.0:
				draw_arc(lp, 11.0, 0, TAU, 20, Styles.GREEN, 1.8, true)
	# missile lock ring
	var mdef: Dictionary = ShipDB.MISSILES[player.loadout.missile]
	if mdef.guidance != "none" and player.missiles_left > 0:
		if player.lock_progress > 0.0:
			var lc := Styles.RED if player.locked else Styles.ORANGE
			draw_arc(sp, bracket + 10.0, -PI / 2.0, -PI / 2.0 + TAU * player.lock_progress, 40, lc, 2.5, true)
			if player.locked and fmod(_warn_blink, 2.0) < 1.2:
				draw_string(f, sp + Vector2(-34, bracket + 26), "LOCK", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Styles.RED)

# ------------------------------------------------------------- offscreen
func _draw_offscreen_and_markers(vp: Vector2) -> void:
	var cam := _cam()
	if cam == null:
		return
	var center := vp * 0.5
	for h in battle.hostile_targets():
		if not is_instance_valid(h) or not h.alive: continue
		# A distant base is one track. Drawing a diamond for every mount
		# turns its silhouette into a red blob when viewed from kilometres away.
		if h is Subsystem and is_instance_valid(h.owner_ship) and h!=player.target:
			if player.global_position.distance_squared_to(h.global_position)>950.*950.: continue
		var behind := cam.is_position_behind(h.global_position)
		var sp := cam.unproject_position(h.global_position)
		var onscreen := not behind and sp.x > 0 and sp.x < vp.x and sp.y > 0 and sp.y < vp.y
		if onscreen:
			if h != player.target:
				draw_arc(sp, 9.0, 0, TAU, 4, Color(1, 0.3, 0.2, 0.55), 1.2, true)
		else:
			var dir2 := (sp - center)
			if behind:
				dir2 = -dir2
			if dir2.length_squared() < 1.0:
				dir2 = Vector2(0, -1)
			dir2 = dir2.normalized()
			var edge := center + dir2 * (minf(vp.x, vp.y) * 0.44)
			var perp := Vector2(-dir2.y, dir2.x)
			var colr := Color(1, 0.3, 0.2, 0.8)
			draw_colored_polygon(PackedVector2Array([edge + dir2 * 10.0, edge + perp * 5.0, edge - perp * 5.0]), colr)
	if _obj_marker_pos.is_finite(): _draw_waypoint(cam,vp)

func _draw_waypoint(cam: Camera3D, vp: Vector2) -> void:
	var local := cam.to_local(_obj_marker_pos)
	var anchor := vp*.5
	var dir := Vector2(local.x,-local.y).normalized()
	if dir.length_squared()<.1: dir = Vector2.DOWN
	var on_screen := local.z < -.1
	if on_screen:
		anchor = cam.unproject_position(_obj_marker_pos)
		on_screen = Rect2(Vector2(102.,116.),vp-Vector2(204.,315.)).has_point(anchor)
	var d := player.global_position.distance_to(_obj_marker_pos)
	var text := ("%.2f km"%(d*.001)) if d>=1000. else ("%d m"%roundi(d))
	var ink := Color(.012,.036,.055,.86)
	var delta := Vector2(0,43.)
	if on_screen:
		var diamond := PackedVector2Array([anchor+Vector2.UP*17.,anchor+Vector2.RIGHT*17.,anchor+Vector2.DOWN*17.,anchor+Vector2.LEFT*17.,anchor+Vector2.UP*17.])
		draw_polyline(diamond,ink,5.,true)
		draw_polyline(diamond,AMBER,2.4,true)
		draw_circle(anchor,2.5,AMBER)
	else:
		var edge := minf(vp.x*.37/maxf(.001,absf(dir.x)),vp.y*.30/maxf(.001,absf(dir.y)))
		anchor = vp*.5+dir*edge
		var wing := dir.orthogonal()*11.
		var arrow := PackedVector2Array([anchor+dir*15.,anchor-dir*11.+wing,anchor-dir*5.,anchor-dir*11.-wing])
		draw_circle(anchor,19.,ink)
		draw_colored_polygon(arrow,AMBER)
		delta = -dir*78.+Vector2(0,6.)
		if local.z>0.: text = "AFT    "+text
	var font := Styles.body_font()
	var width := font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,20).x
	var label := anchor+delta-Vector2(width*.5,0)
	draw_rect(Rect2(label-Vector2(9.,22.),Vector2(width+18.,30.)),ink)
	_text(font,label,text,20,width+3.,AMBER)

# ------------------------------------------------------------- bars
const SKY := Color("9ee8ff")
const PAPER := Color("f6fafb")
const DULL := Color("bed0df")
const AMBER := Color("ffbf76")
const GREEN := Color("82e9bc")

# Asymmetric feathering leaves the optical centre of the frame unobstructed.
# This is a fixed mesh of four quads. It needs no screen copy or blur pass.
func _shade(rect: Rect2, right := false, strength := .84) -> void:
	var start := rect.position.x if not right else rect.end.x
	var sign_x := -1. if right else 1.
	var stops := [0.,.67,.88,1.]
	var alphas := [1.,.844,.34,.0]
	for k in 3:
		var a := Vector2(start+sign_x*stops[k]*rect.size.x,rect.position.y)
		var b := Vector2(start+sign_x*stops[k+1]*rect.size.x,rect.position.y)
		var drop := Vector2(0,rect.size.y)
		var col := Color(.008,.028,.05,strength*alphas[k])
		var edge := Color(.008,.028,.05,strength*alphas[k+1])
		draw_polygon(PackedVector2Array([a,b,b+drop,a+drop]),PackedColorArray([col,edge,edge,col]))

func _text(font: Font, at: Vector2, text: String, px: int, width: float, color := TEXT) -> void:
	if text.is_empty(): return
	var fitted := TextLine.new()
	fitted.add_string(text, font, px)
	fitted.width = width
	fitted.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var origin := at-Vector2(0,fitted.get_line_ascent())
	fitted.draw_outline(get_canvas_item(),origin,3,Color(.005,.017,.024,.68*color.a))
	fitted.draw(get_canvas_item(),origin,color)

func _meter(at: Vector2, width: float, value: float, color: Color) -> void:
	draw_rect(Rect2(at,Vector2(width,6)), Color("415564c0"))
	if value>0.: draw_rect(Rect2(at,Vector2(width*minf(1.,value),6)),color)
	for i in range(1,5):
		draw_line(at+Vector2(width*i/5.,0),at+Vector2(width*i/5.,6),INK,1.5)

func _draw_bars(vp: Vector2, f: Font, bf: Font) -> void:
	var y := vp.y-194.
	_shade(Rect2(0,y,568,194))
	_shade(Rect2(vp.x-466.,y,466,194),true)
	var left := Vector2(216,y+12)
	var spd := roundi(player.linear_velocity.length())
	var thrust := "Boost" if player.boost_on else ("Assist" if player.flight_assist else "Drift")
	_text(f,left+Vector2(0,41),"%03d"%spd,34,136)
	_text(bf,left+Vector2(112 if spd<1000 else 146,40),"m/s   "+thrust,20,164,AMBER if player.boost_on else SKY)
	_text(bf,left+Vector2(0,67),player.display_name,18,266,DULL)
	for i in 3:
		var ratio := player.hull_frac()
		var tint := GREEN if ratio>.35 else HOSTILE
		var label := "Hull"
		if i<2:
			ratio = (player.shield_front if i==0 else player.shield_rear)/maxf(1.,player.shield_max)
			tint = SKY if ratio>.25 else AMBER
			label = "Fore" if i==0 else "Aft"
		var pos := left+Vector2(0,96+i*29)
		_text(bf,pos,label,18,70)
		_meter(pos+Vector2(59,-10),122,ratio,tint)
		_text(bf,pos+Vector2(194,0),"%d%%"%roundi(100.*ratio),18,64,tint)
	var right := Vector2(vp.x-348.,y+12)
	var group: int = player.weapons.group
	var title: String = ShipDB.WEAPONS[player.weapons.wpn_b if group==1 else player.weapons.wpn_a].label
	var stats := ("Linked" if group==2 else ("Group A" if group==0 else "Group B"))
	var reserve := player.weapons.ammo_text()
	stats += ("   /   "+reserve if not reserve.is_empty() else "") + ("   /   FCS" if player.fcs and player.fcs.enabled else "   /   Manual")
	_text(bf,right+Vector2(0,26),title,25,326,PAPER)
	_text(bf,right+Vector2(0,51),stats,17,326,SKY)
	var missile: Dictionary = ShipDB.MISSILES[player.loadout.missile]
	_text(bf,right+Vector2(0,83),"%s  ×%d"%[missile.label,player.missiles_left],18,226,AMBER)
	_text(bf,right+Vector2(231,83),"Flares %02d"%player.cm_left,18,95,DULL)
	_text(bf,right+Vector2(0,122),"Energy",18,90,DULL)
	_meter(right+Vector2(85,112),224,player.energy/player.sdef.energy,SKY)
	_text(bf,right+Vector2(0,153),"Heat",18,90,DULL)
	_meter(right+Vector2(85,143),224,player.heat/player.sdef.heat_cap,HOSTILE if player.overheated else AMBER)

func _draw_target_card(vp: Vector2, f: Font, bf: Font) -> void:
	var t := player.target
	if not is_instance_valid(t) or ("alive" in t and not t.alive): return
	var pos := Vector2(vp.x-348.,68)
	_shade(Rect2(vp.x-452.,54,452,140),true,.79)
	var hostile := _hostile(t)
	var tint := HOSTILE if hostile else GREEN
	var nameplate: String = t.display_name if "display_name" in t else str(t.name)
	_text(bf,pos+Vector2(0,15),nameplate,23,310,PAPER)
	var dist := player.global_position.distance_to(t.global_position)
	var vel: Vector3 = t.get_velocity() if t.has_method("get_velocity") else Vector3.ZERO
	var closing := (player.linear_velocity-vel).dot((t.global_position-player.global_position).normalized())
	_text(bf,pos+Vector2(0,42),"%.0f m    /    Closure  %+.0f m/s"%[dist,closing],17,320,DULL)
	var hp: float = t.hull_frac() if t.has_method("hull_frac") else (t.hp_frac() if t.has_method("hp_frac") else 1.)
	_meter(pos+Vector2(0,58),310,hp,tint)
	if t.has_method("shield_frac"): _meter(pos+Vector2(0,69),310,t.shield_frac(),SKY)
	var status := "MISSILE LOCK" if player.locked else ("ACQUIRING" if player.lock_progress>0. else "TRACKING")
	_text(f,pos+Vector2(0,105),status,15,194,tint)
	_text(bf,pos+Vector2(214,105),"Hull %d%%"%roundi(hp*100),18,110)

# ------------------------------------------------------------- radar
func _draw_radar(vp: Vector2) -> void:
	var c := Vector2(112.,vp.y-101.)
	var R := 74.
	draw_circle(c,R+3.,Color(.013,.06,.085,.8))
	draw_arc(c,R,0,TAU,92,Color(.44,.8,.93,.67),1.6,true)
	draw_arc(c,R*.5,0,TAU,48,Color(.39,.68,.85,.34),1.2,true)
	for j in 24:
		var dir := Vector2.from_angle(j*TAU/24.)
		var major := j%6==0
		draw_line(c+dir*(R-(10. if major else 4.)),c+dir*R,SKY if major else Color(.6,.81,1.,.48),1.4,true)
	for i in [-1,1]:
		var marker := Vector2(.53*i,-.848)
		draw_line(c,c+marker*R,Color(.51,.68,.8,.28),1.3,true)
	draw_string(Styles.body_font(),c+Vector2(-36,92),"2.5 km",HORIZONTAL_ALIGNMENT_CENTER,72,15,DULL)
	# player wedge
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -6), c + Vector2(-4, 4), c + Vector2(4, 4)]), Styles.CYAN)
	var range_m := 2500.0
	var binv := player.global_transform.basis.inverse()
	var contacts: Array = battle.all_combatants()
	for ct in contacts:
		if not is_instance_valid(ct) or ct == player:
			continue
		var rel: Vector3 = binv * (ct.global_position - player.global_position)
		var d := rel.length()
		if d > range_m:
			continue
		# top-down: x → x, -z → up ; elevation as tick
		var p2 := c + Vector2(rel.x, rel.z) / range_m * R
		var hostile: bool = "team" in ct and ct.team == Combatant.TEAM_HOSTILE
		var col := Styles.RED if hostile else Styles.GREEN
		var sz: float = 2.0 + (ct.radar_size if "radar_size" in ct else 1.0)
		if ct == player.target:
			draw_arc(p2, sz + 3.0, 0, TAU, 12, Color.WHITE, 1.0, true)
		draw_circle(p2, sz, col)
		var ytick := clampf(-rel.y / range_m * R, -14, 14)
		draw_line(p2, p2 + Vector2(0, ytick), Color(col.r, col.g, col.b, 0.4), 1.0)
	# incoming missiles blink
	for m in player.incoming:
		if not is_instance_valid(m):
			continue
		var rel: Vector3 = binv * (m.global_position - player.global_position)
		if rel.length() > range_m:
			continue
		if fmod(_warn_blink, 1.0) < 0.55:
			var p2 := c + Vector2(rel.x, rel.z) / range_m * R
			draw_circle(p2, 2.5, Color(1, 0.9, 0.2))

# ------------------------------------------------------------- warnings
func _draw_warnings(vp: Vector2, f: Font) -> void:
	var y := vp.y * 0.30
	if not player.incoming.is_empty():
		var txt := "MISSILE INBOUND  /  %s  FLARES" % Game.action_hint("countermeasure")
		var w := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		draw_string(f, Vector2((vp.x - w) / 2.0, y), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Styles.RED)
	# the guns going quiet needs an explanation, or it reads as a bug
	if player.fcs:
		var reason := player.fcs.inhibit_reason()
		if reason != "":
			_centered(f, reason, vp, y - 26.0, 15, Styles.ORANGE)
	if player.overheated:
		var txt2 := "WEAPONS OVERHEAT"
		var w2 := f.get_string_size(txt2, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		draw_string(f, Vector2((vp.x - w2) / 2.0, y + 26), txt2, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Styles.ORANGE)
	if player.hull_frac() < 0.25:
		var txt3 := "HULL CRITICAL"
		var w3 := f.get_string_size(txt3, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		draw_string(f, Vector2((vp.x - w3) / 2.0, y + 50), txt3, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Styles.RED)

# ------------------------------------------------------------- comms & objectives
func _draw_comms(vp: Vector2, f: Font, bf: Font) -> void:
	var y := 130.
	for i in range(_comms.size()-1,maxi(_comms.size()-2,0)-1,-1):
		var c: Dictionary = _comms[i]
		var para := TextParagraph.new()
		para.add_string(c.text,bf,18)
		para.width = minf(408.,vp.x*.37)
		para.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND
		var height := maxf(para.get_size().y,21.)+41.
		if i!=_comms.size()-1 and y+height>vp.y*.43: break
		var a := clampf(c.t*2.,.0,1.)*(1. if i==_comms.size()-1 else .78)
		_shade(Rect2(0,y,para.width+154.,height),false,.7*a)
		draw_line(Vector2(32.,y+10.),Vector2(32.,y+height-10.),Color(SKY,a),2.)
		_text(f,Vector2(48,y+22),c.speaker,14,para.width,Color(SKY,a))
		para.draw(get_canvas_item(),Vector2(48,y+30),Color(TEXT,a))
		y += height+5.

func _draw_objective(vp: Vector2, f: Font, bf: Font) -> void:
	var width := minf(616.,vp.x*.48)
	_shade(Rect2(0,0,width+80.,119. if _objective_sub else 94.))
	for k in 3:
		draw_line(Vector2(36.+k*8.,40.),Vector2(45.+k*8.,22.),AMBER if k==1 else SKY,4.,true)
	_text(f,Vector2(76,38),battle.mdef.title,17,width-64.,SKY)
	_text(bf,Vector2(36,74),_objective,26,width-34.)
	if _objective_sub: _text(bf,Vector2(36,102),_objective_sub,18,width-33.,DULL)
	_shade(Rect2(vp.x-452.,0.,452.,54.),true,.79)
	_text(bf,Vector2(vp.x-348.,38),"Score",19,106,DULL)
	var digits := "%06d"%score
	draw_string(f,Vector2(vp.x-250.,39),digits,HORIZONTAL_ALIGNMENT_RIGHT,212.,22,AMBER)

func _draw_killfeed(vp: Vector2, bf: Font) -> void:
	var y := 221. if is_instance_valid(player.target) else 83.
	for k in _kill_feed:
		_text(bf,Vector2(vp.x-348,y),k.text,17,322,Color(.92,.966,1.,clampf(k.t,.0,1.)))
		y += 24.

func _draw_hints(vp: Vector2, bf: Font) -> void:
	if not bool(Game.settings.flight_hints) or battle.mission_time>28.: return
	var txt := "%s  Thrust      %s  Target      %s  Fire      %s  Pause"%[Game.action_hint("thrust_forward"),Game.action_hint("cycle_target"),Game.action_hint("fire_primary"),Game.action_hint("pause")]
	var w := bf.get_string_size(txt,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x
	if w>vp.x-968.: return
	var a := minf(1.,(28.-float(battle.mission_time))*.8)
	var pt := Vector2((vp.x-w)*.5,vp.y-36.)
	draw_rect(Rect2(pt-Vector2(21,27),Vector2(w+42.,42.)),Color(.009,.028,.05,.74*a))
	_text(bf,pt,txt,18,w+2.,Color(DULL,a))

# ------------------------------------------------------------- tactical map

func _hostile(body: Node3D) -> bool:
	if body is Subsystem and is_instance_valid(body.owner_ship):
		body = body.owner_ship
	return "team" in body and body.team == Combatant.TEAM_HOSTILE

func step_scope(direction: int, wrap := false) -> void:
	var next := range_index+direction
	range_index = wrapi(next,0,SCAN_RANGES.size()) if wrap else clampi(next,0,SCAN_RANGES.size()-1)
	AudioMgr.play_ui("ui_click",-8.)
	queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if not show_tacmap or get_tree().paused or not visible: return
	var step := 0
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_EQUAL, KEY_PLUS, KEY_KP_ADD]: step = -1
		if event.keycode in [KEY_MINUS, KEY_KP_SUBTRACT]: step = 1
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP: step = -1
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN: step = 1
	if step:
		step_scope(step)
		get_viewport().set_input_as_handled()

func select_track() -> void:
	var tracks: Array = battle.priority_contacts()
	if tracks.is_empty():
		player.set_target(null)
		return
	var current := tracks.find(player.target) if is_instance_valid(player.target) else -1
	var next: Node3D = tracks[(current+1)%tracks.size()]
	player.set_target(next)
	var d := player.global_position.distance_to(next.global_position)
	while range_index<SCAN_RANGES.size()-1 and d>float(SCAN_RANGES[range_index])*.93:
		range_index += 1
	AudioMgr.play_ui("ui_target")

func _contact_glyph(p: Vector2, col: Color, hostile: bool, capital: bool, radius: float) -> void:
	if capital:
		var extents := Vector2(.76,1.22)*radius
		draw_rect(Rect2(p-extents,2.*extents),col,false,2.,true)
		draw_line(p-Vector2(radius*1.25,0),p+Vector2(radius*1.25,0),col,2.,true)
	elif hostile:
		draw_colored_polygon(PackedVector2Array([p+Vector2.UP*radius,p+Vector2.RIGHT*radius,p+Vector2.DOWN*radius,p+Vector2.LEFT*radius]),col)
	else:
		draw_arc(p,radius,0,TAU,32,col,2.4,true)

func _chart_blip(ct: Node3D, centre: Vector2, radius: float, inv: Basis, metres: float, selected: bool) -> void:
	var local := inv*(ct.global_position-player.global_position)
	var v := Vector2(local.x,local.z)
	var col := HOSTILE if _hostile(ct) else GREEN
	var outside := local.length()>metres
	var p := centre + v.limit_length(metres)*radius/metres
	if outside:
		# Off-scale contacts get an outward chevron, never a false range.
		var dir := v.normalized() if v.length_squared()>.01 else Vector2.UP
		p = centre + dir*radius
		var orth := dir.orthogonal()
		draw_polyline(PackedVector2Array([p-orth*6.,p+dir*7.,p+orth*6.]),col,2.,true)
	else:
		var cap := ct is CapitalShip
		var extent := 10. if cap else 6.
		var dv := Vector3.ZERO
		if ct.has_method("get_velocity"): dv = inv*ct.get_velocity()
		var end := (p-centre+Vector2(dv.x,dv.z)*radius*3./metres).limit_length(radius)+centre
		draw_line(p,end,Color(col,.74),1.6,true)
		var altitude := clampf(-local.y*radius/metres,-38.,38.)
		if absf(altitude)>3.:
			var tick := p+Vector2(0.,altitude)
			draw_line(p,tick,Color(col,.5),1.4,true)
			draw_line(tick-Vector2.RIGHT*3.,tick+Vector2.RIGHT*3.,Color(col,.84),1.7)
		_contact_glyph(p,col,_hostile(ct),cap,extent)
	if selected:
		for i in 4:
			draw_arc(p,17.,PI*.5*i+.17,PI*.5*(i+1)-.17,12,PAPER,2.1,true)
		var side := 1. if p.x<centre.x else -1.
		var bend := p+Vector2(side*26.,24. if p.y<centre.y else -24.)
		var key := "%.2f km"%(local.length()/1000.)
		var label := bend+Vector2(4. if side>0. else -95.,6.)
		draw_line(p.direction_to(bend)*17.+p,bend,PAPER,1.3,true)
		draw_rect(Rect2(label-Vector2(3.,19.),Vector2(93.,26.)),INK)
		_text(Styles.body_font(),label,key,19,92.,PAPER)

func _chart_readout(origin: Vector2, width: float, f: Font, bf: Font, inv: Basis) -> void:
	var tracked := player.target
	_text(f,origin,"SELECTED TRACK",18,width,SKY)
	if not is_instance_valid(tracked) or ("alive" in tracked and not tracked.alive):
		_text(bf,origin+Vector2(0,53),"No track selected",30,width,PAPER)
		_text(bf,origin+Vector2(0,95),Game.action_hint("cycle_target")+"   Select a hostile",21,width,DULL)
		return
	var delta := tracked.global_position-player.global_position
	var where := inv*delta
	var v: Vector3 = tracked.get_velocity() if tracked.has_method("get_velocity") else Vector3.ZERO
	var closure := (player.linear_velocity-v).dot(delta.normalized())
	var col := HOSTILE if _hostile(tracked) else GREEN
	var hp: float = tracked.hull_frac() if tracked.has_method("hull_frac") else tracked.hp_frac()
	var title: String = tracked.display_name if "display_name" in tracked else str(tracked.name)
	_text(bf,origin+Vector2(0,53),title,30,width,PAPER)
	var ident := "Hostile" if _hostile(tracked) else "Allied"
	if tracked is Subsystem and is_instance_valid(tracked.owner_ship): ident = tracked.owner_ship.display_name
	elif tracked is CapitalShip: ident += " capital ship"
	elif tracked is EnemyShip: ident += "   /   "+str(EnemyShip.S.keys()[tracked.state]).capitalize()
	_text(bf,origin+Vector2(0,85),ident,20,width,col)
	_meter(origin+Vector2(0,109),width,hp,col)
	var bearing := wrapf(rad_to_deg(atan2(where.x,-where.z)),0.,360.)
	var lines := [["Integrity","%d%%"%roundi(100.*hp)],["Range","%.2f km"%(delta.length()*.001)],["Bearing","%03d°"%(roundi(bearing)%360)],["Elevation","%+d m"%roundi(where.y)],["Closure","%+.0f m/s"%closure]]
	for i in lines.size():
		var at := origin+Vector2(0,152+39*i)
		_text(bf,at,lines[i][0],20,width*.5,DULL)
		draw_string(bf,at,lines[i][1],HORIZONTAL_ALIGNMENT_RIGHT,width,21,PAPER)
	var guns := player.weapons.current_range()
	var in_range := delta.length()<=guns
	_text(f,origin+Vector2(0,370),"GUNS IN RANGE" if in_range else "OUT OF GUN RANGE",17,width,GREEN if in_range else AMBER)
	_text(bf,origin+Vector2(0,401),"Active group    %.2f km"%(guns/1000.),19,width,DULL)

func _draw_tacmap(vp: Vector2, f: Font, bf: Font) -> void:
	draw_rect(Rect2(Vector2.ZERO,vp),Color(.006,.019,.035,.92))
	var factor := minf(vp.x/1560.,vp.y/880.)
	var plate := vp/factor
	draw_set_transform(Vector2.ZERO,0.,Vector2.ONE*factor)
	var mid := plate*.5
	var radius := 308.
	var inv := player.global_basis.transposed()
	var metres := float(SCAN_RANGES[range_index])
	var thin := Color(.36,.69,.83,.3)
	var margin := mid.x-734.
	var rail := mid.x+398.
	var nav_width := 336.
	var header := mid.y-361.
	var footer := mid.y+361.
	draw_line(Vector2(margin,header),Vector2(plate.x-margin,header),thin,1.3)
	draw_line(Vector2(margin,footer),Vector2(plate.x-margin,footer),thin,1.3)
	_text(f,Vector2(margin,header-22.),"TACTICAL",24,312.,PAPER)
	var clock := int(battle.mission_time)
	draw_string(f,Vector2(rail,header-22.),"LIVE     %02d:%02d"%[floori(clock/60.),clock%60],HORIZONTAL_ALIGNMENT_RIGHT,nav_width,19,AMBER)
	_centered(f,"HEADING UP     /     "+("%.2f km"%(metres/1000.)),plate,header-22.,18,SKY)
	draw_circle(mid,radius,Color(.018,.062,.091,.77))
	var beam := Color(.14,.43,.58,.12)
	draw_polygon(PackedVector2Array([mid,mid+Vector2(-.5,-.866)*radius,mid+Vector2(.5,-.866)*radius]),PackedColorArray([Color(beam,0.),beam,beam]))
	for i in range(1,5):
		draw_arc(mid,radius*i/4.,0.,TAU,160,Color(SKY,.52) if i==4 else thin,1.4,true)
	for i in 72:
		var vec := Vector2.UP.rotated(TAU*i/72.)
		var strong := i%9==0
		draw_line(mid+vec*(radius-(18. if strong else 7.)),mid+vec*radius,SKY if strong else thin,1.5,true)
		if strong:
			draw_line(mid,mid+vec*(radius-18.),Color(SKY,.14),1.2,true)
			var at := mid+vec*(radius+26.)
			draw_string(bf,at+Vector2(-30,7),"%03d°"%(i*5),HORIZONTAL_ALIGNMENT_CENTER,60,17,DULL)
	var n_red := 0
	var n_blue := 0
	var target := player.target
	var tracks: Array = battle.all_combatants().duplicate()
	for unit in battle._turret_line:
		if is_instance_valid(unit) and unit.alive: tracks.append(unit)
	for unit in tracks:
		if not is_instance_valid(unit) or unit == player or not unit.alive: continue
		if _hostile(unit): n_red += 1
		else: n_blue += 1
		if unit != target: _chart_blip(unit,mid,radius,inv,metres,false)
	var marker := _obj_marker_pos
	if marker.is_finite():
		var local := inv*(marker-player.global_position)
		var pin := mid+Vector2(local.x,local.z).limit_length(metres)*radius/metres
		draw_rect(Rect2(pin-Vector2(9,9),Vector2(18,18)),AMBER,false,2.2)
		draw_line(mid,pin,Color(AMBER,.57),1.3,true)
		_text(bf,Vector2(margin,mid.y-103.),"Navigation marker     %.2f km"%(local.length()/1000.),20,nav_width,AMBER)
	if is_instance_valid(target) and ("alive" not in target or target.alive):
		_chart_blip(target,mid,radius,inv,metres,true)
	draw_colored_polygon(PackedVector2Array([mid+Vector2(0,-12),mid+Vector2(-9,10),mid+Vector2(0,6),mid+Vector2(9,10)]),PAPER)
	for m in player.incoming:
		if is_instance_valid(m):
			var rel: Vector3 = inv*(m.global_position-player.global_position)
			var p := mid+Vector2(rel.x,rel.z).limit_length(metres)*radius/metres
			draw_arc(p,7.,0,TAU,18,AMBER,2.5,true)
			draw_line(p,p.move_toward(mid,21.),AMBER,2.4,true)
	_text(f,Vector2(margin,mid.y-287.),battle.mdef.title.to_upper(),18,nav_width,SKY)
	draw_multiline_string(bf,Vector2(margin,mid.y-232.),_objective,HORIZONTAL_ALIGNMENT_LEFT,nav_width,28,2,PAPER)
	draw_multiline_string(bf,Vector2(margin,mid.y-160.),_objective_sub,HORIZONTAL_ALIGNMENT_LEFT,nav_width,19,2,DULL)
	_contact_glyph(Vector2(margin+10.,mid.y-41.),HOSTILE,true,false,8.)
	_contact_glyph(Vector2(margin+10.,mid.y+6.),GREEN,false,false,8.)
	_text(bf,Vector2(margin+36.,mid.y-34.),"%02d   Hostile"%n_red,23,nav_width,HOSTILE)
	_text(bf,Vector2(margin+36.,mid.y+13.),"%02d   Allied"%n_blue,23,nav_width,GREEN)
	draw_line(Vector2(margin,mid.y+60.),Vector2(margin+nav_width,mid.y+60.),thin,1.4)
	_text(f,Vector2(margin,mid.y+112.),player.display_name.to_upper(),18,nav_width,SKY)
	var lines := ["Hull", "Shields", "Speed"]
	var data := ["%d%%"%roundi(100.*player.hull_frac()), "%d%%"%roundi(100.*player.shield_frac()),"%.0f m/s"%player.linear_velocity.length()]
	for i in 3:
		var pt := Vector2(margin,mid.y+160.+i*42.)
		_text(bf,pt,lines[i],21,160,DULL)
		draw_string(bf,pt,data[i],HORIZONTAL_ALIGNMENT_RIGHT,nav_width,22,PAPER)
	_chart_readout(Vector2(rail,mid.y-287.),nav_width,f,bf,inv)
	_text(bf,Vector2(rail,mid.y+214.),"Trail shows 3 s of travel",20,nav_width,SKY)
	_text(bf,Vector2(rail,mid.y+248.),"Vertical tick shows elevation",20,nav_width,DULL)
	if not player.incoming.is_empty():
		_centered(f,"MISSILE     /     "+Game.action_hint("countermeasure")+"   FLARES",plate,mid.y+166.,19,AMBER)
	_text(bf,Vector2(margin,footer+48.),Game.action_hint("cycle_target")+"     Select track",21,370.,PAPER)
	_centered(bf,Game.action_hint("target_crosshair")+"     Cycle range"+("" if Game.pad_active else "      /      Wheel or + − to zoom"),plate,footer+48.,21,DULL)
	draw_string(bf,Vector2(rail,footer+48.),Game.action_hint("tactical_map")+"     Return to flight",HORIZONTAL_ALIGNMENT_RIGHT,nav_width,21,SKY)
	draw_set_transform(Vector2.ZERO)
