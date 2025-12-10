extends CharacterBody2D

var SPEED = 200.0
const JUMP_VEL = -150.0

var is_falling = false

@onready var animationPlayer = get_node("AnimatedSprite2D")

func _physics_process(delta: float) -> void:
	# Remove gravity so we can fly freely
	# velocity += get_gravity() * delta

	# horizontal input
	var direction := Input.get_axis("Move Left", "Move Right")
	# vertical input (NEW)
	var vdir := Input.get_axis("Jump", "Down")

	if Input.is_action_pressed("Quit"):
		get_tree().quit()

	# Checks for falling (descending while not on floor)
	if velocity.y > 0 and not is_on_floor():
		is_falling = true
	else:
		is_falling = false

	# --- Horizontal movement & animations (same as yours) ---
	if direction:
		if (is_on_floor()):
			animationPlayer.play("run")
		velocity.x = direction * SPEED
		print(velocity.x)
		if velocity.x < 0:
			animationPlayer.flip_h = true
		if velocity.x > 0:
			animationPlayer.flip_h = false
	else:
		if (is_on_floor()):
			animationPlayer.play("Idle")
		velocity.x = move_toward(velocity.x, 0, 2.0)
		velocity.x = 0

	# --- Vertical flight control (NEW) ---
	if vdir:
		# get_axis returns -1 for the first action ("Move Up"), +1 for the second ("Move Down")
		# In Godot, negative Y is up, so this works directly.
		velocity.y = vdir * SPEED
	else:
		velocity.y = move_toward(velocity.y, 0, 2.0)

	# Falling animation (unchanged)
	if is_falling:
		animationPlayer.play("run")

	# Jump still gives an instant upward burst (kept as-is)
	if Input.is_action_just_pressed("Jump"):
		animationPlayer.play("")
		velocity.y = JUMP_VEL

	move_and_slide()


func _on_exit_area_body_entered(body: Node) -> void:
	if body == self:
		get_tree().current_scene.player_finished_level()
		
