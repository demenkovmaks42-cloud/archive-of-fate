extends CharacterBody3D

@export var move_speed: float = 4.5
@export var mouse_sensitivity: float = 0.002
@export var max_photos: int = 5
@export var photo_cooldown: float = 1.0
@export var ghost_range: float = 18.0
@export var max_charge: float = 100.0
@export var charge_per_photo: float = 20.0
@export var recharge_rate: float = 8.0

@onready var head: Node3D = $Head
@onready var normal_camera: Camera3D = $Head/Camera3D
@onready var photo_camera: Camera3D = $Head/PhotoCamera
@onready var held_camera: Node3D = $Head/PhotoCamera/HeldCamera
@onready var flash_light: OmniLight3D = $Head/PhotoCamera/FlashLight
@onready var flash_overlay: ColorRect = $"../UI/FlashOverlay"
@onready var status_label: Label = $"../UI/HUD/Status"
@onready var photo_label: Label = $"../UI/HUD/PhotoCount"
@onready var charge_label: Label = $"../UI/HUD/ChargeCount"
@onready var charge_bar: ProgressBar = $"../UI/HUD/ChargeBar"
@onready var viewfinder: Control = $"../UI/HUD/Viewfinder"

var camera_equipped := false
var can_take_photo := true
var photos_left: int
var current_charge: float

func _ready() -> void:
	photos_left = max_photos
	current_charge = max_charge
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	normal_camera.current = true
	photo_camera.current = false
	held_camera.visible = false
	flash_light.visible = false
	flash_overlay.visible = false
	viewfinder.visible = false
	_update_hud()

	_add_action("toggle_camera", KEY_Q)
	_add_action("ui_up", KEY_W)
	_add_action("ui_down", KEY_S)
	_add_action("ui_left", KEY_A)
	_add_action("ui_right", KEY_D)
	_add_mouse_action("take_photo", MOUSE_BUTTON_LEFT)

func _add_action(action_name: String, keycode: Key) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	InputMap.action_add_event(action_name, event)

func _add_mouse_action(action_name: String, button: MouseButton) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	var event := InputEventMouseButton.new()
	event.button_index = button
	InputMap.action_add_event(action_name, event)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sensitivity)
		head.rotate_x(-event.relative.y * mouse_sensitivity)
		head.rotation.x = clamp(head.rotation.x, deg_to_rad(-85), deg_to_rad(85))

	if event.is_action_pressed("toggle_camera"):
		_toggle_camera()

	if event.is_action_pressed("take_photo") and camera_equipped:
		_take_photo()

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if event is InputEventMouseButton and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= 18.0 * delta

	var input_vector := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	var direction := (transform.basis * Vector3(input_vector.x, 0, input_vector.y)).normalized()

	if direction:
		velocity.x = direction.x * move_speed
		velocity.z = direction.z * move_speed
	else:
		velocity.x = move_toward(velocity.x, 0, move_speed)
		velocity.z = move_toward(velocity.z, 0, move_speed)

	move_and_slide()

	if not camera_equipped and current_charge < max_charge:
		current_charge = minf(max_charge, current_charge + recharge_rate * delta)
		_update_charge_hud()

func _toggle_camera() -> void:
	camera_equipped = not camera_equipped
	if camera_equipped:
		photo_camera.current = true
		normal_camera.current = false
		photo_camera.fov = 55.0
		held_camera.visible = true
		viewfinder.visible = true
		held_camera.position = Vector3(0.5, -0.55, -0.25)
		held_camera.rotation = Vector3(-0.5, 0.25, 0)
		var tween := create_tween()
		tween.tween_property(held_camera, "position", Vector3(0.34, -0.28, -0.62), 0.28)
		tween.parallel().tween_property(held_camera, "rotation", Vector3(-0.08, 0, 0), 0.28)
		status_label.text = "РЕЖИМ ФОТОКАМЕРЫ — наведи рамку на призрака и нажми ЛКМ"
	else:
		normal_camera.current = true
		photo_camera.current = false
		viewfinder.visible = false
		var tween := create_tween()
		tween.tween_property(held_camera, "position", Vector3(0.5, -0.55, -0.25), 0.28)
		tween.parallel().tween_property(held_camera, "rotation", Vector3(-0.5, 0.25, 0), 0.28)
		tween.tween_callback(func(): held_camera.visible = false)
		status_label.text = "Камера убрана — Q достать фотоаппарат"

func _take_photo() -> void:
	if not can_take_photo:
		status_label.text = "Подожди перезарядку..."
		return
	if photos_left <= 0:
		status_label.text = "Плёнка закончилась"
		return
	if current_charge < charge_per_photo:
		status_label.text = "Недостаточно заряда — убери камеру для подзарядки"
		return

	can_take_photo = false
	photos_left -= 1
	current_charge = maxf(0.0, current_charge - charge_per_photo)
	_update_hud()
	_play_flash()

	var affected := _find_ghosts_in_frame()
	for ghost in affected:
		if is_instance_valid(ghost):
			ghost.receive_photo()

	if affected.size() > 0:
		status_label.text = "СНИМОК СДЕЛАН — призрак попал в кадр"
	else:
		status_label.text = "Снимок сделан — в рамке нет призрака"

	await get_tree().create_timer(photo_cooldown).timeout
	can_take_photo = true

func _find_ghosts_in_frame() -> Array[Node]:
	var found: Array[Node] = []
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var frame_rect := Rect2(viewport_size * 0.10, viewport_size * 0.80)

	for ghost in get_tree().get_nodes_in_group("ghosts"):
		if not is_instance_valid(ghost) or ghost.is_queued_for_deletion():
			continue

		var ghost_position: Vector3 = ghost.global_position + Vector3.UP * 0.45
		if photo_camera.global_position.distance_to(ghost_position) > ghost_range:
			continue
		if photo_camera.is_position_behind(ghost_position):
			continue

		var screen_position: Vector2 = photo_camera.unproject_position(ghost_position)
		if not frame_rect.has_point(screen_position):
			continue

		var query := PhysicsRayQueryParameters3D.create(
			photo_camera.global_position,
			ghost_position,
			1,
			[self]
		)
		query.collide_with_areas = true
		var hit := get_world_3d().direct_space_state.intersect_ray(query)

		if hit.is_empty() or hit.collider == ghost:
			found.append(ghost)

	return found

func _play_flash() -> void:
	flash_light.visible = true
	flash_overlay.visible = true
	flash_overlay.modulate.a = 0.0

	var tween := create_tween()
	tween.tween_property(flash_overlay, "modulate:a", 0.95, 0.045)
	tween.tween_property(flash_overlay, "modulate:a", 0.0, 0.32)
	tween.tween_callback(func():
		flash_light.visible = false
		flash_overlay.visible = false
	)

func _update_hud() -> void:
	photo_label.text = "Плёнка: %d / %d" % [photos_left, max_photos]
	_update_charge_hud()

func _update_charge_hud() -> void:
	var charge_percent := int(round((current_charge / max_charge) * 100.0))
	charge_label.text = "Заряд: %d%%" % charge_percent
	charge_bar.value = charge_percent
