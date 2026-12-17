class_name BlobField
extends RefCounted
## The big blob of the Blob Rescue prototype (SESSION-023) as a damageable grid of
## material. Gameplay only: no physics state, no rendering.
##
## Approximation (documented on purpose): the blob is not a dynamic soft body. A
## soft-body ring cannot hold other bodies inside it (the solver's contacts and
## penetration recovery push overlapping bodies apart), and it would spring back from
## dents. Instead the blob is a grid of square cells, each with a material amount in
## [0, 1]:
## - a cell is solid while material >= SOLID (0.5);
## - BlobRescueGame turns every horizontal run of solid cells in a row into one static
##   SoftBody2D (row_runs()), so jellies collide with the blob through the existing
##   static-body contact pipeline of both backends;
## - an explosion removes material with a linear falloff (damage()), which leaves a
##   crater: cells near the centre empty, cells near the rim thinned. Damage is
##   permanent; nothing regrows;
## - BlobRenderer draws the material as one smooth translucent shape (a linearly
##   filtered mask through a threshold shader), so holes and dents show as the outline
##   receding.
## The blob therefore never moves or wobbles physically (no elasticity at all); its
## "fluid" look is purely visual.
##
## Layout: the grid covers the blob's bounding box plus a one-cell empty margin, so
## every border cell is empty and counts as "outside" for open_to_outside().
## Coordinates: world space; cell (c, r) spans origin + (c, r) * cell .. + cell.

const SOLID := 0.5

var cell: float = 16.0
var origin := Vector2.ZERO
var cols: int = 0
var rows: int = 0
var center := Vector2.ZERO
var radius: float = 130.0
## Material per cell, row-major (index = r * cols + c).
var material := PackedFloat32Array()
## Total material right after reset() (the 100 % health reference).
var initial_total: float = 0.0
## Rows whose solid cells changed in the last damage() call (inclusive), or -1.
var dirty_row_min: int = -1
var dirty_row_max: int = -1
## Centres of the cells the last damage() call turned from solid to empty (for the
## debris effect; nothing in the game depends on it).
var removed_cells := PackedVector2Array()


## Lays out the grid for a blob of `p_radius` around `p_center` (cells of `p_cell` px).
func setup(p_center: Vector2, p_radius: float, p_cell: float) -> void:
	center = p_center
	radius = p_radius
	cell = p_cell
	var reach := radius * 1.3 + cell # the lobes reach up to ~1.25 radius
	cols = ceili(2.0 * reach / cell) + 2
	rows = ceili(2.0 * reach / cell) + 2
	origin = center - Vector2(cols, rows) * cell * 0.5
	material.resize(cols * rows)


## The irregular outline: blob radius at `angle` (radians). Fixed lobes, so every
## restart gives the same shape.
func shape_radius(angle: float) -> float:
	return radius * (1.0 + 0.13 * sin(3.0 * angle + 0.7) + 0.08 * sin(5.0 * angle + 2.1) + 0.05 * sin(2.0 * angle + 1.3))


## True if `point` lies inside the undamaged blob outline.
func in_shape(point: Vector2) -> bool:
	var d := point - center
	return d.length() < shape_radius(d.angle())


## Fills the shape with material and carves the `cavities` ([centre, radius] pairs)
## empty. Border cells always stay empty.
func reset(cavities: Array) -> void:
	initial_total = 0.0
	removed_cells.clear()
	for r in rows:
		for c in cols:
			var m := 0.0
			if c > 0 and r > 0 and c < cols - 1 and r < rows - 1:
				var p := cell_center(c, r)
				if in_shape(p):
					m = 1.0
					for cav in cavities:
						if p.distance_to(cav[0]) < cav[1]:
							m = 0.0
							break
			material[r * cols + c] = m
			initial_total += m
	dirty_row_min = 0
	dirty_row_max = rows - 1


func cell_center(c: int, r: int) -> Vector2:
	return origin + (Vector2(c, r) + Vector2(0.5, 0.5)) * cell


func cell_rect(c: int, r: int) -> Rect2:
	return Rect2(origin + Vector2(c, r) * cell, Vector2(cell, cell))


## The cell containing `point`, or (-1, -1) outside the grid.
func cell_at(point: Vector2) -> Vector2i:
	var q := (point - origin) / cell
	var c := floori(q.x)
	var r := floori(q.y)
	if c < 0 or r < 0 or c >= cols or r >= rows:
		return Vector2i(-1, -1)
	return Vector2i(c, r)


func is_solid(c: int, r: int) -> bool:
	if c < 0 or r < 0 or c >= cols or r >= rows:
		return false
	return material[r * cols + c] >= SOLID


func is_solid_at(point: Vector2) -> bool:
	var k := cell_at(point)
	return k.x >= 0 and is_solid(k.x, k.y)


## True if a circle of `rad` around `p` overlaps a solid cell.
func circle_touches_solid(p: Vector2, rad: float) -> bool:
	var k0 := cell_at(p - Vector2(rad, rad))
	var k1 := cell_at(p + Vector2(rad, rad))
	var c0 := 0 if k0.x < 0 else k0.x
	var r0 := 0 if k0.y < 0 else k0.y
	var c1 := cols - 1 if k1.x < 0 else k1.x
	var r1 := rows - 1 if k1.y < 0 else k1.y
	if k0.x < 0 and k1.x < 0:
		return false
	for r in range(r0, r1 + 1):
		for c in range(c0, c1 + 1):
			if not is_solid(c, r):
				continue
			var rect := cell_rect(c, r)
			var nearest := Vector2(clampf(p.x, rect.position.x, rect.end.x), clampf(p.y, rect.position.y, rect.end.y))
			if nearest.distance_squared_to(p) <= rad * rad:
				return true
	return false


## Removes material around `at`: amount * (1 - d / blast_radius) from every cell whose
## centre is within blast_radius (d = distance to the centre). Returns the material
## removed. Sets dirty_row_min/max to the rows whose solidity changed (-1 if none).
func damage(at: Vector2, blast_radius: float, amount: float) -> float:
	dirty_row_min = -1
	dirty_row_max = -1
	removed_cells.clear()
	var removed := 0.0
	var k0 := cell_at(at - Vector2(blast_radius, blast_radius))
	var k1 := cell_at(at + Vector2(blast_radius, blast_radius))
	var c0 := maxi(k0.x, 0) if k0.x >= 0 else 0
	var r0 := maxi(k0.y, 0) if k0.y >= 0 else 0
	var c1 := k1.x if k1.x >= 0 else cols - 1
	var r1 := k1.y if k1.y >= 0 else rows - 1
	for r in range(r0, r1 + 1):
		for c in range(c0, c1 + 1):
			var i := r * cols + c
			var m := material[i]
			if m <= 0.0:
				continue
			var d := cell_center(c, r).distance_to(at)
			if d >= blast_radius:
				continue
			var cut := minf(m, amount * (1.0 - d / blast_radius))
			var after := m - cut
			material[i] = after
			removed += cut
			if m >= SOLID and after < SOLID:
				removed_cells.append(cell_center(c, r))
			if (m >= SOLID) != (after >= SOLID):
				dirty_row_min = r if dirty_row_min < 0 else mini(dirty_row_min, r)
				dirty_row_max = maxi(dirty_row_max, r)
	return removed


## Remaining material as a fraction of the initial amount.
func health_fraction() -> float:
	if initial_total <= 0.0:
		return 0.0
	var total := 0.0
	for m in material:
		total += m
	return total / initial_total


## Horizontal runs of solid cells in row `r` as world rectangles (each one cell high).
func row_runs(r: int) -> Array[Rect2]:
	var result: Array[Rect2] = []
	var c := 0
	while c < cols:
		if not is_solid(c, r):
			c += 1
			continue
		var start := c
		while c < cols and is_solid(c, r):
			c += 1
		result.append(Rect2(origin + Vector2(start, r) * cell, Vector2(c - start, 1) * cell))
	return result


## Number of solid cells.
func solid_count() -> int:
	var n := 0
	for m in material:
		if m >= SOLID:
			n += 1
	return n


## True if the empty cell region containing `point` connects (through empty cells,
## 4-neighbour) to the grid border, i.e. something there can get out of the blob.
## False if `point` is in a solid cell or in an enclosed pocket.
func open_to_outside(point: Vector2) -> bool:
	var k := cell_at(point)
	if k.x < 0:
		return true
	if is_solid(k.x, k.y):
		return false
	var seen := PackedByteArray()
	seen.resize(cols * rows)
	var stack: Array[Vector2i] = [k]
	seen[k.y * cols + k.x] = 1
	while not stack.is_empty():
		var q: Vector2i = stack.pop_back()
		if q.x == 0 or q.y == 0 or q.x == cols - 1 or q.y == rows - 1:
			return true
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = q + d
			var i := n.y * cols + n.x
			if seen[i] == 0 and not is_solid(n.x, n.y):
				seen[i] = 1
				stack.append(n)
	return false


## Writes the material into `image` (cols x rows, FORMAT_L8), one pixel per cell.
func write_mask(image: Image) -> void:
	for r in rows:
		for c in cols:
			var m := clampf(material[r * cols + c], 0.0, 1.0)
			image.set_pixel(c, r, Color(m, m, m))
