class_name DistanceConstraint
extends RefCounted
## A batch of distance constraints between particle pairs, stored in packed
## arrays so solving allocates nothing.
##
## Used twice per body: perimeter edges (i, i+1) for stretch resistance, and
## "skip" edges (i, i+2) as a simple, stable bending constraint.
##
## PBD projection for C = |pb - pa| - rest:
##   dp_a = +k * wa / (wa + wb) * C * n,   dp_b = -k * wb / (wa + wb) * C * n
## where n = (pb - pa) / |pb - pa| and k is the per-iteration stiffness.
## XPBD migration: replace k with a lambda update using compliance / dt^2.

var index_a := PackedInt32Array()
var index_b := PackedInt32Array()
var rest_lengths := PackedFloat32Array()


func clear() -> void:
	index_a.clear()
	index_b.clear()
	rest_lengths.clear()


func add(a: int, b: int, rest_length: float) -> void:
	index_a.append(a)
	index_b.append(b)
	rest_lengths.append(rest_length)


func count() -> int:
	return index_a.size()


func solve(body: SoftBody2D, k: float) -> void:
	if k <= 0.0:
		return
	var pos := body.positions # shared storage, see SoftBody2D note
	var inv := body.inv_masses
	var ia := index_a
	var ib := index_b
	var rest := rest_lengths
	for c in ia.size():
		var a := ia[c]
		var b := ib[c]
		var wa := inv[a]
		var wb := inv[b]
		var w := wa + wb
		if w <= 0.0:
			continue
		var pa := pos[a]
		var pb := pos[b]
		var delta := pb - pa
		var length := delta.length()
		if length < 1e-6:
			continue
		var correction := delta * (k * (length - rest[c]) / (length * w))
		pos[a] = pa + correction * wa
		pos[b] = pb - correction * wb
