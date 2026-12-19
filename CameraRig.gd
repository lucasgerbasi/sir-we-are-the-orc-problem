extends Camera2D

var bounds := Vector2(1152, 648)
var home := Vector2.ZERO
var overview := false
var controls_enabled := true
var saved_position := Vector2.ZERO
var saved_zoom := 1.0
var dragging := false
var following := false
var follow_available := false
var follow_target := Vector2.ZERO

func setup(world_size: Vector2i, spawn: Vector2) -> void:
	bounds = Vector2(world_size)
	home = spawn
	saved_zoom = _follow_zoom()
	overview = true
	_position_overview()
	saved_position = home + Vector2(140, 0) / saved_zoom
	_clamp_position()
	make_current()

func start_follow() -> void:
	follow_available = true
	following = true
	follow_target = home
	overview = false
	zoom = Vector2.ONE * _follow_zoom()
	position = home + Vector2(140, 0) / zoom.x
	_clamp_position()

func show_overview() -> void:
	if not overview:
		saved_position = position
		saved_zoom = zoom.x
	overview = true
	following = false
	_position_overview()

func stop_follow() -> void:
	follow_available = false
	following = false

func set_follow_target(target: Vector2) -> void:
	follow_target = target

# Smallest zoom that still fills the whole screen with the map, so the empty
# space around the map is never visible.
func _fit_zoom() -> float:
	var view := get_viewport_rect().size
	return maxf(view.x / bounds.x, view.y / bounds.y) * 1.002

func _follow_zoom() -> float:
	return maxf(1.2, _fit_zoom() * 1.6)

func _position_overview() -> void:
	zoom = Vector2.ONE * _fit_zoom()
	position = bounds * 0.5

func _clamp_position() -> void:
	if overview:
		return
	var half := get_viewport_rect().size * 0.5 / zoom
	position.x = clampf(position.x, half.x, bounds.x - half.x) if half.x * 2 < bounds.x else bounds.x * 0.5
	position.y = clampf(position.y, half.y, bounds.y - half.y) if half.y * 2 < bounds.y else bounds.y * 0.5

func _unhandled_input(event: InputEvent) -> void:
	if not controls_enabled:
		dragging = false
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F and follow_available:
			following = not following
			overview = false
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_TAB:
			following = false
			overview = not overview
			if overview:
				saved_position = position
				saved_zoom = zoom.x
				_position_overview()
			else:
				zoom = Vector2.ONE * saved_zoom
				position = saved_position
			_clamp_position()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_HOME:
			following = false
			overview = false
			zoom = Vector2.ONE
			position = home + Vector2(260, 0)
			_clamp_position()
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE or event.button_index == MOUSE_BUTTON_RIGHT:
			dragging = event.pressed
		if event.pressed and (event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var before: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * event.position
			var factor := 1.15 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15
			zoom = Vector2.ONE * clampf(zoom.x * factor, _fit_zoom(), 3.0)
			force_update_scroll()
			var after: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * event.position
			position += before - after
			overview = false
			following = false
			_clamp_position()
			force_update_scroll()
			get_viewport().set_input_as_handled()
	if event is InputEventMouseMotion and dragging:
		following = false
		position -= event.relative / zoom
		overview = false
		_clamp_position()

func _process(delta: float) -> void:
	if not controls_enabled:
		return
	var direction := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		direction.x -= 1
	if Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		direction.x += 1
	if Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		direction.y -= 1
	if Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		direction.y += 1
	if following and direction == Vector2.ZERO:
		var target := follow_target + Vector2(140, 0) / zoom
		position = position.lerp(target, 1.0 - exp(-3.0 * delta))
		_clamp_position()
	if direction != Vector2.ZERO:
		following = false
		position += direction.normalized() * (520.0 / zoom.x) * delta
		overview = false
		_clamp_position()
