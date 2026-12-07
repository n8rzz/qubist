extends RefCounted
## Placement and line rules. Pure functions over a grid and a piece.
##
## Placement: every cube lands inside the grid on an empty cell, and at least
## one cube is supported, meaning it sits on the floor (h = 0) or directly on
## top of an existing block. Side contact does not count, and a cube resting on
## another cube of the same piece does not count. Other cubes may overhang.
##
## Lines: a straight run of cells across the whole grid along X, Y or H. A line
## is full when every cell in it holds a block.

const AXIS_X := 0
const AXIS_Y := 1
const AXIS_H := 2
const AXES := [AXIS_X, AXIS_Y, AXIS_H]

const _DOWN := Vector3i(0, 0, -1)


static func can_place(grid, piece, origin: Vector3i) -> bool:
	var supported := false
	for c in piece.cells_at(origin):
		if not grid.in_bounds(c) or grid.is_filled(c):
			return false
		if c.z == 0 or grid.is_filled(c + _DOWN):
			supported = true
	return supported


## Every origin where the piece can be placed, layer by layer from the floor.
static func legal_positions(grid, piece) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	_scan(grid, piece, out)
	return out


static func has_any_legal(grid, piece) -> bool:
	return _scan(grid, piece, null)


## Appends every legal origin to `out`, in floor-up order, and returns whether
## there is at least one. Pass `out` as null to only ask the question: the scan
## then stops at the first origin and allocates nothing (#375).
##
## There are two ways round the grid: try every origin the piece's bounding
## box can take, or try only the origins that put one of its cubes in a hole.
## The second is far cheaper on a full tower, where the holes are few and most
## pieces fit nowhere, and dearer on an empty one, where every cell is a hole
## but only part of the grid can hold an origin. So count both and take the
## smaller (#368). Either way the origins come out floor-up, so callers that
## index into `out` are unaffected.
static func _scan(grid, piece, out) -> bool:
	var span := Vector3i(
		grid.width - piece.size.x + 1, grid.depth - piece.size.y + 1, grid.height - piece.size.z + 1
	)
	if span.x < 1 or span.y < 1 or span.z < 1:
		# The piece is bigger than the grid, so it fits nowhere.
		return false
	# empty_count() is a running total, so this costs nothing; listing the
	# holes does cost a pass over the grid, and is left until they are wanted.
	if grid.empty_count() < span.x * span.y * span.z:
		return _scan_holes(grid, piece, span, out)
	return _scan_origins(grid, piece, span, out)


## `_scan` over every origin the piece's bounding box can take.
static func _scan_origins(grid, piece, span: Vector3i, out) -> bool:
	var found := false
	for h in range(span.z):
		for y in range(span.y):
			for x in range(span.x):
				var origin := Vector3i(x, y, h)
				if can_place(grid, piece, origin):
					if out == null:
						return true
					out.append(origin)
					found = true
	return found


## `_scan` over only the origins that land the piece's first cube in a hole.
##
## Every cube of a placed piece sits in an empty cell, so a legal origin
## always puts that one cube in one of them: no spot is missed. Two holes
## never give the same origin, so none is tried twice. `Grid.empty_cells()`
## lists the holes floor-up, and taking the same offset off each of them
## keeps that order, so the origins need no sorting.
static func _scan_holes(grid, piece, span: Vector3i, out) -> bool:
	var found := false
	var anchor: Vector3i = piece.cells[0]
	for hole: Vector3i in grid.empty_cells():
		var origin := hole - anchor
		if (
			origin.x < 0
			or origin.x >= span.x
			or origin.y < 0
			or origin.y >= span.y
			or origin.z < 0
			or origin.z >= span.z
		):
			continue
		if can_place(grid, piece, origin):
			if out == null:
				return true
			out.append(origin)
			found = true
	return found


## The cells of the line along `axis` that passes through `through`.
static func line_cells(grid, axis: int, through: Vector3i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	match axis:
		AXIS_X:
			for x in range(grid.width):
				out.append(Vector3i(x, through.y, through.z))
		AXIS_Y:
			for y in range(grid.depth):
				out.append(Vector3i(through.x, y, through.z))
		AXIS_H:
			for h in range(grid.height):
				out.append(Vector3i(through.x, through.y, h))
		_:
			push_error("Unknown axis %d" % axis)
	return out


static func is_full(grid, cells: Array) -> bool:
	for c in cells:
		if not grid.is_filled(c):
			return false
	return true


## Full lines that pass through any of `cells`, each listed once.
## Returns an Array of { "axis": int, "cells": Array[Vector3i] }.
static func full_lines_through(grid, cells: Array) -> Array:
	var seen := {}
	var lines: Array = []
	for c in cells:
		for axis in AXES:
			var key := _line_key(axis, c)
			if seen.has(key):
				continue
			seen[key] = true
			var run := line_cells(grid, axis, c)
			if is_full(grid, run):
				lines.append({"axis": axis, "cells": run})
	return lines


static func _line_key(axis: int, c: Vector3i) -> Vector3i:
	match axis:
		AXIS_X:
			return Vector3i(AXIS_X, c.y, c.z)
		AXIS_Y:
			return Vector3i(AXIS_Y, c.x, c.z)
		_:
			return Vector3i(AXIS_H, c.x, c.y)
