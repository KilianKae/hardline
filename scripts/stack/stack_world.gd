class_name StackWorld
extends RefCounted
## The physics world every tower on this peer lives in: an off-screen
## SubViewport with its own World2D, so its gravity, sleep and solver
## settings are Teeterline's own and nothing else shares the space. It never
## renders (the views draw the towers from their rows).

## Tall towers of many boxes need a stiff solver (24 let settled blocks creep
## and shake loose; 48 halves those losses and stays cheap).
const SOLVER_ITERATIONS := 48

static func make() -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(4, 4)
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.world_2d = World2D.new()
	var space := vp.world_2d.space
	PhysicsServer2D.area_set_param(space, PhysicsServer2D.AREA_PARAM_GRAVITY, StackTower.GRAVITY * StackTower.PX)
	PhysicsServer2D.area_set_param(space, PhysicsServer2D.AREA_PARAM_GRAVITY_VECTOR, Vector2.DOWN)
	PhysicsServer2D.space_set_param(space, PhysicsServer2D.SPACE_PARAM_SOLVER_ITERATIONS, SOLVER_ITERATIONS)
	PhysicsServer2D.space_set_param(space, PhysicsServer2D.SPACE_PARAM_BODY_LINEAR_VELOCITY_SLEEP_THRESHOLD, 0.12 * StackTower.PX)
	PhysicsServer2D.space_set_param(space, PhysicsServer2D.SPACE_PARAM_BODY_ANGULAR_VELOCITY_SLEEP_THRESHOLD, 0.08)
	PhysicsServer2D.space_set_param(space, PhysicsServer2D.SPACE_PARAM_BODY_TIME_TO_SLEEP, 0.4)
	return vp
