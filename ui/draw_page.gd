class_name DrawPage
extends Control
## A page to draw an outline on, for shapes that are pulled or spun.

signal drawn

const SIDE_PX: float = 330.0
const SNAP: float = 0.05

var shape: String = "pull"
var points: PackedVector2Array = []

var _mouse: Vector2 = Vector2.ZERO


func _init() -> void:
	custom_minimum_size = Vector2.ONE * SIDE_PX


func start(new_shape: String, old: PackedVector2Array) -> void:
	shape = new_shape
	points = old.duplicate()
	queue_redraw()


func clear() -> void:
	points = []
	drawn.emit()
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_mouse = _to_page(event.position)
		queue_redraw()
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click == null or not click.pressed:
		return
	if click.button_index == MOUSE_BUTTON_LEFT and points.size() < int(Parts.rules()["most_points"]):
		points.append(_mouse)
	elif click.button_index == MOUSE_BUTTON_RIGHT and not points.is_empty():
		points.remove_at(points.size() - 1)
	drawn.emit()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2.ONE * SIDE_PX), Color("#F4EFE2"))
	var page: Rect2 = Rect2(_to_screen(Vector2(-0.5, 0.5)), Vector2.ONE * SIDE_PX * 0.9)
	for i: int in 11:
		var at: float = page.position.x + page.size.x * i / 10.0
		draw_line(Vector2(at, page.position.y), Vector2(at, page.end.y), Color(0, 0, 0, 0.1))
		draw_line(Vector2(page.position.x, at), Vector2(page.end.x, at), Color(0, 0, 0, 0.1))
	if shape == "spin":
		draw_rect(Rect2(page.position, Vector2(page.size.x / 2.0, page.size.y)), Color(0, 0, 0, 0.12))
		draw_line(_to_screen(Vector2(0, -0.5)), _to_screen(Vector2(0, 0.5)), Color("#D9573B"), 3.0)
	var line: PackedVector2Array = []
	for point: Vector2 in points:
		line.append(_to_screen(point))
	if ShapeSolids.problem_with(shape, points).is_empty():
		draw_colored_polygon(line, Color("#1D355755"))
	for i: int in line.size():
		draw_line(line[i], line[(i + 1) % line.size()], Color("#1D3557"), 2.0, true)
		draw_circle(line[i], 5.0, Color("#D9573B") if i == 0 else Color("#1D3557"))
	draw_circle(_to_screen(_mouse), 4.0, Color("#D9573B99"))


func _to_page(at: Vector2) -> Vector2:
	var page: Vector2 = (at / SIDE_PX - Vector2.ONE * 0.5) / 0.9
	page = Vector2(page.x, -page.y).snappedf(SNAP)
	return page.clamp(Vector2(0.0 if shape == "spin" else -0.5, -0.5), Vector2(0.5, 0.5))


func _to_screen(at: Vector2) -> Vector2:
	return (Vector2(at.x, -at.y) * 0.9 + Vector2.ONE * 0.5) * SIDE_PX
