extends RefCounted
## Haptic feedback for moves (#27): a light tap when a piece lands, a medium
## pulse when a line clears and a heavy one when several clear at once.
##
## Does nothing while `enabled` is off (the Haptics setting) or on devices
## without a vibration motor.

## Each pulse is {"ms": how long it buzzes, "amplitude": how hard, 0 to 1}.
## A named record rather than an inner class because a `const` can't hold an
## object.
const TAP := {"ms": 15, "amplitude": 0.3}
const CLEAR := {"ms": 30, "amplitude": 0.6}
const BIG_CLEAR := {"ms": 50, "amplitude": 1.0}

var enabled := true
## Sends one pulse as (duration_ms, amplitude). Tests swap this out.
var vibrate: Callable = Input.vibrate_handheld


## The pulse for clearing `lines` lines at once, or an empty dictionary for
## none.
static func clear_pulse(lines: int) -> Dictionary:
	if lines <= 0:
		return {}
	return CLEAR if lines == 1 else BIG_CLEAR


## A piece was placed.
func tap() -> void:
	_send(TAP)


## `lines` lines were cleared together.
func clear(lines: int) -> void:
	_send(clear_pulse(lines))


func _send(pulse: Dictionary) -> void:
	if enabled and not pulse.is_empty():
		vibrate.call(pulse.ms, pulse.amplitude)
