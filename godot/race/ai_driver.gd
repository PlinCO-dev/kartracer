class_name AiDriver
extends BotDriver
## A rival. Follows the racing line at its own pace, moves off it to pass or to give room, brakes for
## the kart ahead when there is no way by, and hands over to AiWallRecovery when it has hit something.

const MARGIN := 0.80            # a kart's middle stays this far off the walls
var me: Racer
var field: Array[Racer] = []
var shift := 0.0                # metres off the racing line, to the right
var boxed := false              # stuck behind someone
var yellow := false             # inside a local yellow: 70 % throttle, no passing
var recovery: AiWallRecovery
var _side := 0.0
var _patience := 0.0

func think(dt: float) -> void:
	var k := me.body.solver
	var t := k.track
	var want := 0.0
	var ease := 1.0
	boxed = false
	var here := me.at()
	for o in field:
		if o == me or o.body.ghost:
			continue
		var ok := o.body.solver
		var gap := wrapf(o.at() - here, -t.n * t.ds / 2.0, t.n * t.ds / 2.0)
		if gap < -1.6 or gap > 9.0:
			continue
		var side := ok.track_n - k.track_n
		var closing := k.u - ok.u
		if gap > 1.0:
			# Someone ahead. Pick the wider side and commit to it.
			if absf(side) < 1.45 and (closing > -0.4 or gap < 3.0):
				if yellow or _patience < 0.0:
					ease = minf(ease, clampf((gap - 2.1) / 2.2, 0.0, 1.0))
					boxed = true
				else:
					if _side == 0.0:
						_side = -1.0 if ok.track_n > 0.0 else 1.0
					want = ok.track_n + _side * 1.62 - t.line_o[k.track_i]
					if gap < 2.5 and absf(side) < 1.25:
						ease = minf(ease, clampf((gap - 1.9) / 1.2, 0.0, 1.0))
						boxed = true
		elif absf(side) < 1.9:
			# Alongside: leave a kart's width.
			want = ok.track_n - signf(side) * 1.62 - t.line_o[k.track_i]
	if want == 0.0:
		_side = 0.0
	_patience = _patience - dt if boxed else minf(_patience + dt * 0.5, 2.5)
	if _patience < -1.2:
		_patience = 1.5
		_side = -_side
	shift = move_toward(shift, want, dt * 2.2)
	var i := k.track_i
	var room := t.wall - MARGIN
	shift = clampf(shift, -room - t.line_o[i], room - t.line_o[i])
	drive(k, t)
	# Off the line there is less road to turn in.
	throttle *= clampf(1.0 - 0.10 * absf(shift) * clampf(absf(t.line_k[(i + 6) % t.n]) * 9.0, 0.0, 1.0), 0.6, 1.0)
	if ease < 1.0:
		throttle *= ease
		brake = maxf(brake, (1.0 - ease) * 0.22)
	if yellow:
		throttle = minf(throttle, 0.70)
	if recovery:
		recovery.adjust(self, dt)

func _off(t: TrackData, i: int) -> float:
	return clampf(t.line_o[i] + shift, MARGIN - t.wall, t.wall - MARGIN)
