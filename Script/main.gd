extends Node2D

@onready var tile_layer: TileMapLayer = $TileMapLayer
@onready var player: CharacterBody2D = $Player
@onready var exit: Node2D = $Exit

# ---- UI / Timer / Score ----
@onready var score_label: Label = $CanvasLayer/ScoreLabel
@onready var timer_label: Label = $CanvasLayer/TimerLabel
@onready var game_timer: Timer = $CanvasLayer/GameTimer

var time_passed: int = 0
const TIME_LIMIT: int = 60  # seconds

# ---- Credits scene ----
@export var credits_scene: PackedScene = preload("res://Scene/GodotCredits.tscn")

# ---- Exit SFX ----
@onready var exit_sfx_player: AudioStreamPlayer = $ExitSFX
@export var exit_sfx: AudioStream

# ---- Maze Settings ----
const PASSAGE_W_TILES: int = 2
const FIT_TO_VIEWPORT: bool = true

# (Kept for reference; not required when using Terrain auto-tiling)
const WALL_SOURCE: int = 0
const WALL_ATLAS: Vector2i = Vector2i(0, 0)

var MAZE_SIZE: Vector2i = Vector2i(31, 21)  # logical cells (odd x odd)
const DIRS: Array[Vector2i] = [
	Vector2i(0, -2), Vector2i(2, 0), Vector2i(0, 2), Vector2i(-2, 0)
]
var grid: PackedByteArray
var map_offset_px: Vector2 = Vector2.ZERO

# ---- Terrain IDs (match your TileSet) ----
const TERRAIN_SET: int = 0   # e.g., "Walls"
const TERRAIN_WALL: int = 0  # e.g., "Wall"

func _ready() -> void:
	randomize()
	_generate_and_build()

	# Timer system
	time_passed = 0
	update_ui()
	game_timer.timeout.connect(_on_game_timer_timeout)

	# Exit SFX: if an exported stream is provided, assign it
	if exit_sfx and exit_sfx_player:
		exit_sfx_player.stream = exit_sfx
	# (Make sure the ExitSFX node's volume/bus are sane; "SFX" bus recommended)

	# Exit signal hookup
	if exit.has_signal("body_entered"):
		exit.body_entered.connect(_on_exit_touched)

# ---------------- TIMER / SCORE ----------------

func _on_game_timer_timeout() -> void:
	time_passed += 1

	# Time limit reached? Go to credits.
	if time_passed >= TIME_LIMIT:
		game_timer.stop()
		_go_to_credits()
		return

	update_ui()

func update_ui() -> void:
	var remaining: int = max(0, TIME_LIMIT - time_passed)
	timer_label.text = "Time: %d" % remaining
	score_label.text = "Score: %d" % Global.score

func player_finished_level() -> void:
	# --- Play exit SFX and give it a tiny moment before reload ---
	if exit_sfx_player:
		# If you left the stream on the node instead of export, this still works
		if not exit_sfx_player.playing:
			exit_sfx_player.play()
	# Wait briefly so the attack of the sound is audible
	await get_tree().create_timer(0.25).timeout
	# -------------------------------------------------------------

	# Convert elapsed time to points and reload level
	Global.score += time_passed
	Global.Levels_complete += 1
	update_ui()
	get_tree().reload_current_scene()

func _on_exit_touched(body: Node) -> void:
	if body == player:
		player_finished_level()

func _go_to_credits() -> void:
	if credits_scene:
		get_tree().change_scene_to_packed(credits_scene)
	else:
		push_warning("credits_scene is not assigned and no preload path found.")

# ---------------- MAZE GENERATION ----------------

func _generate_and_build() -> void:
	if FIT_TO_VIEWPORT:
		var tile_px: Vector2i = tile_layer.tile_set.tile_size
		var vp_px: Vector2 = get_viewport_rect().size
		var tiles_fit: Vector2i = Vector2i(
			int(vp_px.x / float(tile_px.x)),
			int(vp_px.y / float(tile_px.y))
		)
		MAZE_SIZE = Vector2i(
			_to_odd(max(5, tiles_fit.x / PASSAGE_W_TILES)),
			_to_odd(max(5, tiles_fit.y / PASSAGE_W_TILES))
		)

	grid = PackedByteArray()
	grid.resize(MAZE_SIZE.x * MAZE_SIZE.y)
	for i in grid.size():
		grid[i] = 0

	var start: Vector2i = _random_odd_cell()
	_carve_maze(start)
	_paint_tilemap_scaled(PASSAGE_W_TILES)

	var tiles_x: int = MAZE_SIZE.x * PASSAGE_W_TILES
	var tiles_y: int = MAZE_SIZE.y * PASSAGE_W_TILES
	var tile_px2: Vector2i = tile_layer.tile_set.tile_size
	var map_px: Vector2 = Vector2(tiles_x * tile_px2.x, tiles_y * tile_px2.y)
	var vp_px2: Vector2 = get_viewport_rect().size
	map_offset_px = (vp_px2 - map_px) * 0.5
	tile_layer.position = map_offset_px

	player.position = tile_layer.map_to_local(_cell_to_tile_center(start, PASSAGE_W_TILES)) + map_offset_px
	var far: Vector2i = _farthest_reachable(start)
	exit.position = tile_layer.map_to_local(_cell_to_tile_center(far, PASSAGE_W_TILES)) + map_offset_px

	if player.has_node("Camera2D"):
		var cam: Camera2D = player.get_node("Camera2D")
		cam.position = player.position

# ---------------- HELPERS ----------------

func _to_odd(n: int) -> int:
	return n if (n % 2) == 1 else n - 1

func _idx(p: Vector2i) -> int:
	return p.y * MAZE_SIZE.x + p.x

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < MAZE_SIZE.x and p.y < MAZE_SIZE.y

func _is_wall(p: Vector2i) -> bool:
	return grid[_idx(p)] == 0

func _set_passage(p: Vector2i) -> void:
	grid[_idx(p)] = 1

func _random_odd(n: int) -> int:
	var r: int = randi_range(1, n - 2)
	return r if r % 2 == 1 else (r - 1 if r > 1 else 1)

func _random_odd_cell() -> Vector2i:
	return Vector2i(_random_odd(MAZE_SIZE.x), _random_odd(MAZE_SIZE.y))

func _carve_maze(start: Vector2i) -> void:
	_set_passage(start)
	var stack: Array[Vector2i] = [start]

	while stack.size() > 0:
		var current: Vector2i = stack.back()
		var dirs: Array[Vector2i] = DIRS.duplicate() as Array[Vector2i]
		dirs.shuffle()

		var carved: bool = false
		for d: Vector2i in dirs:
			var nxt: Vector2i = current + d
			if _in_bounds(nxt) and _is_wall(nxt):
				var between: Vector2i = current + d / 2
				_set_passage(between)
				_set_passage(nxt)
				stack.append(nxt)
				carved = true
				break
		if not carved:
			stack.pop_back()

func _cell_to_tile_center(cell: Vector2i, scale: int) -> Vector2i:
	var base: Vector2i = cell * scale
	return base + Vector2i(scale / 2, scale / 2)

# ---- Terrain auto-tiling (Array[Vector2i]) ----
func _paint_tilemap_scaled(scale: int) -> void:
	tile_layer.clear()

	var wall_cells: Array[Vector2i] = []

	# Collect every wall cell at scaled resolution
	for y in range(MAZE_SIZE.y):
		for x in range(MAZE_SIZE.x):
			if _is_wall(Vector2i(x, y)):
				var base: Vector2i = Vector2i(x * scale, y * scale)
				for dy in range(scale):
					for dx in range(scale):
						wall_cells.append(base + Vector2i(dx, dy))

	# Use Terrain connect so Godot picks proper corners/edges automatically
	if wall_cells.size() > 0:
		tile_layer.set_cells_terrain_connect(wall_cells, TERRAIN_SET, TERRAIN_WALL, true)

	# Passages remain empty

func _neighbors_passages(p: Vector2i) -> Array[Vector2i]:
	var res: Array[Vector2i] = []
	for d in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		var q: Vector2i = p + d
		if _in_bounds(q) and not _is_wall(q):
			res.append(q)
	return res

func _farthest_reachable(start: Vector2i) -> Vector2i:
	var q: Array[Vector2i] = [start]
	var dist: Dictionary[Vector2i, int] = {}
	dist[start] = 0
	var far: Vector2i = start

	while q.size() > 0:
		var cur: Vector2i = q.pop_front()
		for n: Vector2i in _neighbors_passages(cur):
			if not dist.has(n):
				dist[n] = dist[cur] + 1
				q.append(n)
				if dist[n] > dist[far]:
					far = n
	return far
