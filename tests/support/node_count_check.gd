extends RefCounted
## Part of the game screen smoke test (tests/smoke_main.gd): how many nodes
## the game screen keeps, and what they are made of (#356).
##
## Every screen, its sky backdrop and all of the backdrop's parts are built at
## startup and kept for the life of the app (#240, #314), so the count is
## flat: it is the same on Home, in the game and on Stats, it doesn't move
## with a view change, a crossfade or Christmas, and `nodes` climbing over a
## session means a leak. Growth during a run is already caught by the
## benchmark scene's leak check; this is the startup baseline, so a change
## that doubles it is caught in CI rather than on a phone.
##
## The sky parts are counted exactly, since that is the figure that doubled
## between the 2026-11-28 and 2026-12-03 device runs. The rest of the tree is
## held under a ceiling, so ordinary UI work doesn't have to edit a test.
## Raise NODE_BUDGET, and update the node figures in docs/performance.md, when
## the screen grows for a reason.

const SkyBackdrop := preload("res://game/sky_backdrop.gd")
const SkyView := preload("res://game/sky_view.gd")

## The game screen, Home and Stats each carry one backdrop.
const SKY_BACKDROPS := 3
## See tests/test_sky_backdrop.gd for what the 116 are.
const PARTS_PER_BACKDROP := 116
const NODE_BUDGET := 900


## Checks `main`, a game screen in the tree, adding to `failures`. Leaves the
## sky on the view it found.
static func run(main, failures: Array[String]) -> void:
	var total := count(main)
	var backdrops := backdrops_under(main)
	print(
		"Game screen nodes: %d, of them %d sky parts" % [total, SKY_BACKDROPS * PARTS_PER_BACKDROP]
	)
	if total > NODE_BUDGET:
		failures.append("the screen keeps %d nodes, over the %d budget" % [total, NODE_BUDGET])
	if backdrops.size() != SKY_BACKDROPS:
		failures.append("expected %d sky backdrops, found %d" % [SKY_BACKDROPS, backdrops.size()])
	for backdrop in backdrops:
		if backdrop.get_child_count() != PARTS_PER_BACKDROP:
			failures.append(
				(
					"a backdrop under %s holds %d parts, expected %d"
					% [backdrop.get_parent().name, backdrop.get_child_count(), PARTS_PER_BACKDROP]
				)
			)

	var was: Array[String] = [SkyView.season, SkyView.time_of_day]
	var was_christmas: bool = SkyView.christmas
	for view in [["winter", "night"], ["summer", "day"]]:
		for christmas in [false, true]:
			SkyView.christmas = christmas
			# Not instant, so both of a backdrop's view slots are in use.
			SkyView.show(view[0], view[1])
			for backdrop in backdrops:
				backdrop.refresh()
			var now := count(main)
			if now != total:
				failures.append(
					(
						"%s %s%s left the screen with %d nodes, not %d"
						% [view[0], view[1], " at Christmas" if christmas else "", now, total]
					)
				)
	SkyView.christmas = was_christmas
	SkyView.show(was[0], was[1], true)
	for backdrop in backdrops:
		backdrop.refresh()


## How many nodes `node` and its children are.
static func count(node: Node) -> int:
	var total := 1
	for child in node.get_children():
		total += count(child)
	return total


## Every sky backdrop under `node`, in tree order.
static func backdrops_under(node: Node, found: Array[Node] = []) -> Array[Node]:
	if node.get_script() == SkyBackdrop:
		found.append(node)
	for child in node.get_children():
		backdrops_under(child, found)
	return found
