extends Control
## The track is sampled in world space at most five times per second. Events
## record the pilot's position at the instant of a confirmed kill. The two
## arrays stay bounded even on a long survival run. Nothing is written to disk.
const SKY := Color("93deff")
const PAPER := Color("f6fafb")
const MUTED := Color("acc0d2")
const WARM := Color("ffbe70")
const BAD := Color("ff826e")
const LINE := Color(.61,.8,.89,.26)
var path := PackedVector3Array()
var events := PackedVector3Array()
var clock := 0.
var cadence := .2
var distance := 0.
var peak := 0.
var _previous := Vector3.ZERO
var result: Dictionary
var menu: Button
var again: Button
var _panel: HBoxContainer

func record(ship: RigidBody3D, delta: float) -> void:
	var pos := ship.global_position
	if not path.is_empty(): distance += pos.distance_to(_previous)
	_previous = pos
	peak = maxf(peak,ship.linear_velocity.length())
	clock -= delta
	if clock>0. and not path.is_empty(): return
	clock += cadence
	if path.size()>=2400:
		for i in 1200: path[i] = path[2*i]
		path.resize(1200)
		cadence *= 2.
	path.append(pos)

func confirm() -> void:
	if events.size()>=100: events.remove_at(0)
	events.append(_previous)

func present(data: Dictionary) -> void:
	result = data
	if path.is_empty() or path[-1]!=_previous: path.append(_previous)
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_panel = HBoxContainer.new()
	_panel.add_theme_constant_override("separation",19)
	add_child(_panel)
	again = Styles.button("Replay sortie" if data.victory else "Fly again",21,WARM)
	menu = Styles.button("Main menu" if Game.return_plan.is_empty() else "Return to orbit",21,SKY)
	for button in [again,menu]:
		button.custom_minimum_size = Vector2(260,62)
		_panel.add_child(button)
	again.pressed.connect(func(): Game.start_mission(result.id))
	menu.pressed.connect(func():
		if Game.return_plan.is_empty(): Game.goto_menu()
		else: Game.return_to_flight())
	resized.connect(_layout)
	_layout()
	(menu if data.victory else again).grab_focus.call_deferred()

func _layout() -> void:
	_panel.position = size*.5 + Vector2(-703.,298.)
	queue_redraw()

func _label(at: Vector2, text: String, px: int, color: Color, width := 735., heading := false) -> void:
	var font := Styles.title_font() if heading else Styles.body_font()
	draw_string(font,at,text,HORIZONTAL_ALIGNMENT_LEFT,width,px,color)

func _draw() -> void:
	if result.is_empty(): return
	var mid := size*.5
	var ink := Color(.006,.019,.034,.95)
	draw_polygon(PackedVector2Array([Vector2.ZERO,Vector2(size.x,0),size,Vector2(0,size.y)]),
		PackedColorArray([ink,Color(ink,.77),Color(ink,.82),ink]))
	draw_set_transform(mid)
	var tint := SKY if result.victory else BAD
	var left := -703.
	for k in 3:
		draw_line(Vector2(left+10.*k,-343.),Vector2(left+12.+10.*k,-366.),WARM if k==1 else tint,5.,true)
	_label(Vector2(left+54.,-344.),"FLIGHT RECORDER     /     "+str(result.title).to_upper(),19,tint,1000.,true)
	draw_line(Vector2(left,-307.),Vector2(704.,-307.),LINE,1.5)
	_label(Vector2(left,-205.),"Mission complete" if result.victory else "Mission failed",57,PAPER,770.,true)
	draw_multiline_string(Styles.body_font(),Vector2(left,-151.),str(result.note),HORIZONTAL_ALIGNMENT_LEFT,675.,25,2,MUTED)
	_label(Vector2(left,-35.),"%06d"%int(result.score),59,WARM,440.,true)
	_label(Vector2(left+354.,-42.),"POINTS",19,MUTED,271.,true)
	draw_line(Vector2(left,0.),Vector2(left+607.,0.),LINE,1.5)
	var keys := ["Confirmed kills","Accuracy","Elapsed time","Peak speed"]
	var times := int(result.time)
	var vals := [str(result.kills),"%d%%"%roundi(100.*result.accuracy),"%02d:%02d"%[floori(times/60.),times%60],"%.0f m/s"%peak]
	for i in 4:
		var y := 62.+i*47.
		_label(Vector2(left,y),keys[i],24,MUTED)
		draw_string(Styles.body_font(),Vector2(left+240.,y),vals[i],HORIZONTAL_ALIGNMENT_RIGHT,366.,26,PAPER)
	_plot(Rect2(113.,-218.,592.,426.))
	draw_set_transform(Vector2.ZERO)

func _plot(box: Rect2) -> void:
	_label(box.position+Vector2(0,-29.),str(result.ship).to_upper(),18,SKY,box.size.x,true)
	draw_rect(box,Color(.012,.061,.095,.60))
	for i in 9:
		var x := box.position.x+box.size.x*i/8.
		var y := box.position.y+box.size.y*i/8.
		draw_line(Vector2(x,box.position.y),Vector2(x,box.end.y),Color(SKY,.12),1.)
		draw_line(Vector2(box.position.x,y),Vector2(box.end.x,y),Color(SKY,.12),1.)
	var bounds := Rect2(Vector2(path[0].x,path[0].z),Vector2.ZERO)
	for pos in path: bounds = bounds.expand(Vector2(pos.x,pos.z))
	var zoom := minf((box.size.x-92.)/maxf(120.,bounds.size.x),(box.size.y-90.)/maxf(120.,bounds.size.y))
	var offset := box.get_center()-bounds.get_center()*zoom
	var points := PackedVector2Array()
	for pos in path:
		var p := offset + Vector2(pos.x,pos.z)*zoom
		if points.is_empty() or points[-1].distance_squared_to(p)>1.:
			points.append(p)
	if points.size()>1:
		draw_polyline(points,Color(SKY,.16),7.,true)
		draw_polyline(points,SKY,2.,true)
	for pos in events:
		var at := offset+Vector2(pos.x,pos.z)*zoom
		if not box.has_point(at): continue
		draw_line(at-Vector2(6,6),at+Vector2(6,6),WARM,2.4,true)
		draw_line(at-Vector2(-6,6),at+Vector2(-6,6),WARM,2.4,true)
	draw_arc(points[0],8.,0,TAU,32,PAPER,2.5,true)
	draw_circle(points[-1],5.,PAPER)
	var length_m := pow(10.,floorf(log(156./zoom)/log(10.)))
	if length_m*zoom<70.: length_m*=2.
	if length_m*zoom<55.: length_m*=2.
	var low := box.position+Vector2(22.,box.size.y-25.)
	draw_line(low,low+Vector2.RIGHT*length_m*zoom,SKY,2.)
	_label(low+Vector2(0,-8.),"%.0f m"%length_m if length_m<1000. else "%.1f km"%(length_m/1000.),16,MUTED)
	_label(Vector2(box.position.x,box.end.y+47.),"Flight path     /     %.2f km flown"%(distance/1000.),23,PAPER)
	_label(Vector2(box.position.x,box.end.y+88.),"○  Launch        ×  Confirmed kill        •  Final position",20,MUTED)
