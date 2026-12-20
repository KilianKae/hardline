class_name PitHuman
extends RefCounted
## Model players that drive the knobs the way people do, not the way the
## bots do (pitline_feel_test, pitline_gen_test, and the host's check of a
## fresh maze before it is raced).
## - Keyboard: each axis is a key held or not (through PitLocal.key_knobs,
##   so the knob leans while held and springs back), decided from what they
##   saw a reaction time ago (partly seeing where the ball is heading), held
##   for at least a short press, with now and then a press held too long.
## - Gamepad: the stick sets the lean directly, with the same reaction time,
##   a gentle hand and a shaky one.
## Each aims for a point ahead on the racing line at a speed they trust,
## slower near holes and bends (the line's care), and leans to close the
## gap between that velocity and the ball's. Rivals' jolts (one every 3-7 s)
## are on, like a race.

const LIMIT := 120.0
const PAD_GAIN := 4.0

var name := ""
var keys := true
var react := 0.2
var think := 0.1
var vmax := 0.1
var min_press := 0.08
var dead := 0.02
var overhold := 0.1
var shaky := 0.1
var look := 0.02
## How much of their own reaction time they see ahead (0..1).
var predict := 0.8
var pad_gain := PAD_GAIN

func _init(p_name := "", p_keys := true, p_react := 0.2, p_vmax := 0.1, p_shaky := 0.1, p_predict := 0.8) -> void:
	name = p_name
	keys = p_keys
	react = p_react
	vmax = p_vmax
	shaky = p_shaky
	predict = p_predict

static func novice() -> PitHuman:
	return PitHuman.new("keys novice", true, 0.26, 0.07, 0.1, 0.6)

static func casual() -> PitHuman:
	return PitHuman.new("keys casual", true, 0.2, 0.1, 0.1, 0.8)

static func pad() -> PitHuman:
	return PitHuman.new("pad casual", false, 0.2, 0.1, 0.12, 0.8)

static func expert() -> PitHuman:
	return PitHuman.new("keys expert", true, 0.15, 0.13, 0.1, 1.0)

## One run: {time (0 if not finished in LIMIT), falls, jolt_sinks (falls
## within 1.5 s of a jolt while the knobs were level), sunk (hole indices),
## cancelled}. `job`: a PitPicker job; a cancelled one ends the run early
## (checked every 2 s of play, so stopping a search never waits long).
func play(maze: PitMaze, seed: int, jolts := true, limit := LIMIT, job := {}) -> Dictionary:
	var sim := PitSim.new(maze, 1000 + seed)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77 + seed * 13
	sim.release()
	var dt := 1.0 / 60.0
	var t := 0.0
	var knob := Vector2.ZERO
	var down := Vector2.ZERO
	var held := Vector2.ZERO  # how long each key has been in its state
	var plan: Array = []  # [apply_at, decision]
	var next_think := 0.0
	var next_jolt := rng.randf_range(3.0, 7.0)
	var idle_jolt := -10.0
	var jolt_sinks := 0
	var sunk := PackedInt32Array()
	var frames := 0
	var cancelled := false
	while t < limit and sim.state != PitSim.State.DONE:
		frames += 1
		if frames % 120 == 0 and not job.is_empty() and PitPicker.cancelled(job):
			cancelled = true
			break
		if t >= next_think:
			next_think = t + think * rng.randf_range(0.8, 1.2)
			plan.append([t + react * rng.randf_range(0.8, 1.25), decide(sim, rng)])
		while not plan.is_empty() and float(plan[0][0]) <= t:
			var want: Vector2 = plan.pop_front()[1]
			if keys:
				for k in range(2):
					var w := signf(want[k]) if absf(want[k]) > dead else 0.0
					# A press lasts at least min_press; now and then too long.
					if w != down[k] and held[k] >= min_press:
						if down[k] != 0.0 and rng.randf() < overhold:
							continue
						down[k] = w
						held[k] = 0.0
			else:
				var stick := (want * pad_gain).clamp(Vector2(-1, -1), Vector2(1, 1))
				stick += Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * shaky
				down = stick.clamp(Vector2(-1, -1), Vector2(1, 1))
		held += Vector2(dt, dt)
		if keys:
			knob = PitLocal.key_knobs(knob, down, false, dt)
		else:
			knob = down
		if sim.state != PitSim.State.ROLL:
			knob = Vector2.ZERO
			down = Vector2.ZERO
			plan.clear()
		sim.input = knob
		if jolts and t >= next_jolt:
			next_jolt = t + rng.randf_range(3.0, 7.0)
			sim.jolt()
			if knob.length() < 0.05:
				idle_jolt = t
		var falls_before := sim.falls
		sim.advance(dt)
		if sim.falls > falls_before:
			sunk.append(sim.sink_hole)
			if t - idle_jolt < 1.5:
				jolt_sinks += 1
		t += dt
	return {"time": sim.finish_time if sim.state == PitSim.State.DONE else 0.0, "falls": sim.falls,
		"jolt_sinks": jolt_sinks, "sunk": sunk, "cancelled": cancelled}

## The velocity change the player wants now (board metres per second).
func decide(sim: PitSim, rng: RandomNumberGenerator) -> Vector2:
	if sim.state != PitSim.State.ROLL:
		return Vector2.ZERO
	var maze := sim.maze
	var speed := sim.vel.length()
	var target := maze.point_at(sim.path_s + look + speed * 0.25, sim._path_i)
	var care := maze.care_at(sim.path_s + look, sim._path_i)
	# People see where the ball is heading and steer for that, partly.
	var g := PitSim.local_gravity(sim.tilt)
	var a := Vector2(g.x, g.z) * PitSim.ROLL
	var ahead := react * predict
	var p := sim.pos + sim.vel * ahead + a * (0.5 * ahead * ahead)
	var v := sim.vel + a * ahead
	var to := target - p
	var want := Vector2.ZERO
	if to.length() > 0.001:
		want = to.normalized() * minf(vmax * care * rng.randf_range(0.85, 1.15), to.length() * 4.0 + 0.015)
	return want - v
