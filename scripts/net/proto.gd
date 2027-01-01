class_name Proto
extends RefCounted
## Wire protocol. Every message is a positional Array `[kind, ...fields]`
## encoded with var_to_bytes (objects never allowed). The schema below
## lists each kind's field types; `Net` drops anything that does not match
## before the game sees it, and only accepts each kind from the side that
## may send it. Raise PROTOCOL for any layout or meaning change.

const PROTOCOL := 30

# Client -> host
const HELLO := 1     # [protocol:int, name:String]
const STATE := 2     # [life:int, seq:int, pos:Vector2, aim:float, weapon:int, flags:int]
## A round fired (every pellet's angle; `shot` counts up per player, never reused).
const SHOT := 3      # [life:int, weapon:int, shot:int, origin:Vector2, angles:PackedFloat32Array]
const THROW := 4     # [life:int, token:int, origin:Vector2, velocity:Vector2]
const BYE := 5       # []
const PING := 6      # []  keepalive while the client has nothing else to say (dead, results)
const RELOAD := 7    # [life:int, weapon:int]  a finished reload (cancelled ones send nothing)

# Host -> client
const WELCOME := 20  # [your_id:int, protocol:int, state:Dictionary]  roster rows end with is_bot
const REFUSE := 21   # [reason:String]
const SNAP := 22     # [seq:int, time:float, players:Array, time_left:float]  per client: only players it can see
const JOINED := 23   # [id:int, name:String, color:int, is_bot:bool]
const LEFT := 24     # [id:int]
## Someone fired: peers draw the projectiles. `gid` names a missile (rocket,
## launcher grenade) for EXPLODE, -1 for bullets.
const SHOT_FX := 25  # [shooter:int, weapon:int, shot:int, origin:Vector2, angles:PackedFloat32Array, gid:int]
const DAMAGE := 26   # [victim:int, attacker:int, amount:int, hp:int, armor:int]
const KILL := 27     # [victim:int, killer:int, weapon:int, killer_kills:int, victim_deaths:int, at:Vector2]
const RESPAWN := 28  # [id:int, life:int, pos:Vector2]  pos is zero except for the owner (fog of war)
const LOADOUT := 29  # [reserve:PackedInt32Array, clip:PackedInt32Array, grenades:int, picked:int]
const PICKUP := 30   # [pickup_id:int, available:bool, by:int]
const PROP := 31     # [prop_id:int, hp:int, alive:bool]
const GRENADE := 32  # [gid:int, thrower:int, token:int, origin:Vector2, velocity:Vector2]
const EXPLODE := 33  # [pos:Vector2, radius:float, gid:int, kind:int]
const MATCH := 34    # [phase:int, time_left:float, frag_limit:int, winner:int]
const CORRECT := 35  # [life:int, pos:Vector2]

# Host -> client, game modes (ids 50-59; rules in scripts/game/modes/)
const MODE := 50        # [state:Dictionary]  GameMode.state(): on change (<= 4 Hz), every 2 s; also in the welcome
const KILL_EVENT := 51  # [victim:int, killer:int, events:int, streak:int, ended:int, killer_kills:int]  after KILL; GameMode.EV_*
const TEAM := 52        # [id:int, team:int, shade:int]  team 1 red / 2 blue; shade indexes GameMode.TEAM_COLORS[team]
const MODE_EVENT := 53  # [kind:int, id:int, value:int]  GameMode.ME_*: level up, demoted, hill moved, team lead

# Arsenal (40-49)
## Client -> host: one of the sender's bullets hit a player (kind 0) or a
## prop (kind 1) at `at` (scripts/game/arsenal_server.gd validates it).
const HIT := 40      # [life:int, shot:int, pellet:int, kind:int, target:int, at:Vector2]
## A player's power-up (Powerups.Kind), seconds left and overshield; kind -1:
## gone (`left` 1 when it ran out, 0 when lost by death or a new match).
const POWER := 41    # [id:int, kind:int, left:float, shield:float]
## A power pad (slot 0 power weapon, 1 power-up): which pad, which item,
## on the pad now, seconds until it spawns (-1 waiting for the holder), taken by.
const PAD := 42      # [slot:int, pad:int, item:int, ready:bool, eta:float, by:int]

# Match loop (60-69): phases between matches, results, map vote, looks, emotes.
# Host -> client
const FLOW := 60      # [phase:int, left:float]  MatchServer.Phase and the seconds it lasts (results, vote, countdown)
const RESULTS := 61   # [winner:int, rows:Array]  rows in final order, see MatchStats.results_rows
const VOTES := 62     # [options:PackedStringArray, votes:PackedInt32Array]  map ids (+ "random"), flat [id, option, ...]
const MAP := 63       # [map_id:String, mode:String]  rebuild the world in place (next match)
const LOOK_SET := 64  # [id:int, color:int, hat:int]  granted colour and hat
const EMOTED := 65    # [id:int, emote:int]  to everyone who can see the player
# Client -> host
const VOTE := 66      # [option:int]
const LOOK := 67      # [color:int, hat:int]  preferred colour (-1 any) and hat (0 none), right after the welcome
const EMOTE := 68     # [emote:int]

# Skidline racing (70-99; scripts/race/). A race host's WELCOME state has
# game "race"; every peer routes to the race scene from it.
# Client -> host
const R_STATE := 70   # [seq:int, pos:Vector2, rot:float, vel:Vector2, steer:float, flags:int]  30 Hz, own car
const R_GRAB := 71    # [box:int]  drove through an item box
const R_USE := 72     # [item:int, pos:Vector2, rot:float]  used the held item
const R_HIT := 73     # [fid:int]  own car ran over a hazard (oil): the host removes it
const R_VOTE := 74    # [option:int]
const R_LOOK := 75    # [color:int, body:int, paint:int]  colour wish (-1 any), body style, paint job
const R_HORN := 76    # [horn:int]
# Host -> client
const R_SNAP := 80    # [seq:int, time:float, rows:Array, race_time:float]  rows: RaceCar.ROW layout
const R_FLOW := 81    # [phase:int, left:float]  RaceServer.Phase and its seconds left
const R_SETUP := 82   # [setup:Dictionary]  the next race: track, laps, mode, items, grid, round
const R_LAP := 83     # [id:int, lap:int, lap_time:float, best:float]  lap is the one just started
const R_FINISH := 84  # [id:int, place:int, time:float, best_lap:float]
const R_RESULTS := 85 # [rows:Array, standings:Array]
const R_BOX := 86     # [box:int, ready:bool, by:int]
const R_ITEM := 87    # [item:int]  to the owner: the item it holds now (-1 none)
const R_FX := 88      # [kind:int, fid:int, owner:int, pos:Vector2, rot:float, target:int]
const R_SPIN := 89    # [victim:int, by:int, kind:int]  to everyone: the victim's owner spins it
const R_GONE := 90    # [fid:int, pos:Vector2]  an oil slick or rocket is gone (rockets burst at pos)
const R_VOTES := 91   # [options:PackedStringArray, votes:PackedInt64Array]  (id, option) pairs
const R_LOOK_SET := 92 # [id:int, color:int, body:int, paint:int]
const R_HONK := 93    # [id:int, horn:int]
const R_OUT := 94     # [id:int, place:int]  knocked out (Knockout mode)

# Tiltline (100-119; scripts/tilt/). A Tiltline host's WELCOME state has
# game "tilt". Each peer simulates its own machine; the host checks claims
# and keeps the score.
# Client -> host
## 30 Hz: rod ends (left, right), the ball's centre, TiltSim.Ball, board*16+target, ball speed.
const T_STATE := 100  # [seq:int, bar:Vector2, ball:Vector2, ball_state:int, code:int, speed:float]
## The ball fell into a hole: kind 0 the lit target (with the bonus shown), 1 any other.
const T_EVENT := 101  # [kind:int, code:int, bonus:int, at:Vector2]
# Host -> client
## rows: [id, bar:Vector2, ball:Vector2, ball_state, code, balls, score, speed]
const T_SNAP := 110   # [seq:int, time:float, rows:Array, round_left:float]
const T_FLOW := 111   # [phase:int, left:float]  TiltServer.Phase and its seconds left
const T_SETUP := 112  # [setup:Dictionary]  seed, round, minutes
## The host's count after an event: TiltServer.EV_* (target, miss, clear, over, fix).
const T_SCORE := 113  # [id:int, score:int, code:int, balls:int, event:int, points:int]
const T_RESULTS := 114 # [rows:Array]  [id, name, score, code, color] in final order

# Keepline (160-179; scripts/keep/). A Keepline host's WELCOME state has
# game "keep"; every peer routes to the keep scene from it. The host
# simulates the sparks; each player reports its own ward.
# Client -> host
const K_STATE := 160  # [seq:int, off:float, move:float, flags:int]  30 Hz: own ward offset, input, KeepServer.F_HOLD
const K_LOOK := 161   # [color:int]  colour wish (-1 any), right after the welcome
# Host -> client
## seats: [off, bricks, flags, ward_mul] x4; balls: [id, pos, vel, held_by, last, wait]; orb: [kind, pos, left]
const K_SNAP := 170   # [seq:int, time:float, seats:Array, balls:Array, orb:Array, round_time:float]
const K_FLOW := 171   # [phase:int, left:float]  KeepServer.Phase and its seconds left
const K_SETUP := 172  # [setup:Dictionary]  seats, roster, round, wins, best of
## KeepSim.Ev at host time `time` (clients play it when their view gets there).
const K_EVENT := 173  # [kind:int, seat:int, arg:int, pos:Vector2, time:float]
const K_RESULTS := 174 # [rows:Array]  [id, name, color, bot, wins, kos, smashed] in final order

# Pitline tilt-maze duel (120-139; scripts/pitline/). A Pitline host's
# WELCOME state has game "pitline". Each peer simulates its own board; the
# host checks checkpoint and finish claims and relays ghost positions.
# Client -> host
const M_STATE := 120   # [seq:int, pos:Vector2, tilt:Vector2, state:int, progress:float]  20 Hz, own ball
const M_CHECK := 121   # [cp:int, time:float]  passed checkpoint cp (0-based) at race time
const M_FALL := 122    # [hole:int]
const M_FINISH := 123  # [time:float]  sank into the goal cup
# Host -> client
const M_SNAP := 130    # [time:float, rows:Array]  rows [id, pos:Vector2, state:int, progress:float, cp:int]
const M_FLOW := 131    # [phase:int, left:float]  PitServer.Phase and its seconds left
const M_SETUP := 132   # [setup:Dictionary]  maze, round, wins to take, jolts (+ rows, geo)
const M_CP := 133      # [id:int, cp:int, time:float]  an accepted checkpoint
const M_FINISHED := 134 # [id:int, time:float]  an accepted finish
const M_RESULTS := 135 # [rows:Array, match_over:bool]
const M_RESET := 136   # [id:int, cp:int]  a claim did not hold: back to checkpoint cp (0 = start)
const M_FELL := 137    # [id:int, hole:int]

# Dropline marble racing (140-159; scripts/marble/). A marble host's WELCOME
# state has game "marble"; the host simulates every marble, clients predict
# their own and replay unacknowledged inputs on each snapshot.
# Client -> host
const MB_INPUT := 140  # [seq:int, pushes:PackedFloat32Array]  60 Hz: the last few (x, z, buttons) triples, oldest first, ending at seq
const MB_LOOK := 141   # [color:int, pattern:int]  colour wish (-1 any) and marble pattern
# Host -> client
const MB_SNAP := 150   # [tick:int, race_time:float, rows:Array]  30 Hz; rows: MarbleServer.row() layout
const MB_FLOW := 151   # [phase:int, left:float]  MarbleServer.Phase and its seconds left
const MB_SETUP := 152  # [setup:Dictionary]  course, round, rounds, grid
const MB_CHECK := 153  # [id:int, cp:int, time:float]  passed checkpoint cp (1-based)
const MB_FINISH := 154 # [id:int, place:int, time:float]
const MB_RESULTS := 155 # [rows:Array, standings:Array, final:bool]
const MB_FALL := 156   # [id:int, cp:int]  fell off (respawns at checkpoint cp)
const MB_LOOK_SET := 157 # [id:int, color:int, pattern:int]
const MB_BUMP := 158   # [a:int, b:int, speed:float]  a hard knock (sound, sparks)

# Party (340-359; scripts/net/party.gd). A party is one Net session that
# outlives the games: while everyone sits in the party view the host's
# WELCOME state has game "party"; P_GO moves everyone (a fresh HELLO /
# WELCOME with the next game's host scene). Net handles these kinds itself,
# outside the game's message stream.
# Client -> host
const P_PICK := 340    # [game:String]  a member's suggestion (a Games id, "" none)
const P_READY := 341   # [ready:int]  1 ready, 0 not
# Host -> client
const P_STATE := 350   # [state:Dictionary]  Party.state(): members, pick, playing (on change, every 2 s)
const P_GO := 351      # [game:String]  everyone moves to this game ("party": back to the party view) and says hello again
const P_PAUSE := 352   # [paused:int, by:String]  party host froze (1) or resumed (0) the active game for everyone
# Teeterline tower stacker (180-199; scripts/stack/). A Teeterline host's
# WELCOME state has game "stack". Each peer simulates its own towers; the
# host deals the pieces (a seed), checks height, lives and finish claims,
# relays every tower to everyone and routes hexes.
# Client -> host
## 10 Hz: the tower's pieces, StackPieces.ROW floats each (the piece in play last).
const S_STATE := 180  # [seq:int, rows:PackedFloat32Array, height:float, flags:int]
const S_PLACED := 181 # [n:int]  piece n of the deal was let go
const S_CLEAN := 182  # [n:int]  piece n came to rest flat with nothing lost
const S_FALL := 183   # [falls:int]  pieces lost so far this round
const S_CURSE := 184  # [target:int]  send the ready hex at a rival
const S_FINISH := 185 # [height:float]  stood over the ribbon for StackTower.HOLD
const S_LOOK := 186   # [color:int]  colour wish (-1 any), right after the welcome
# Host -> client
const S_TOWER := 190  # [id:int, seq:int, rows:PackedFloat32Array, flags:int]  a relayed tower
const S_FLOW := 191   # [phase:int, left:float]  StackServer.Phase and its seconds left
const S_SETUP := 192  # [setup:Dictionary]  mode, seed, round, match, wins, finish, hexes
## rows [id, height, lives, charge, curse, placed, flags] (StackServer.B_*)
const S_BOARD := 193  # [rows:Array]
const S_CURSED := 194 # [from:int, to:int, kind:int]  a hex on its way (StackCurses)
const S_FINISHED := 195 # [id:int, place:int, time:float]
const S_RESULTS := 196 # [rows:Array, match_over:bool]
const S_OUT := 197    # [id:int]  out of lives
const S_REJECT := 198 # [id:int, what:int]  a claim did not hold (StackServer.R_*)
const S_COLOR := 199  # [id:int, color:int]
# Timberline block-pull tower (200-219; scripts/pull/). A Timberline host's
# WELCOME state has game "pull". The turn-taker's machine simulates its own
# pull and streams every block's transform; the host keeps the tower between
# turns, checks the stream for a fall and relays it to everyone else.
# frames: PullTower.STRIDE floats a block (position xyz, quaternion xyzw).
# Client -> host
const P_PULL := 200    # [turn:int, seq:int, stage:int, sel:int, view:Vector2, strain:float, frames:PackedFloat32Array]  30 Hz while it is the sender's turn
const P_DONE := 201    # [turn:int, result:int, frames:PackedFloat32Array]  the turn is over: 0 placed and the tower stood, 1 it fell
# Host -> client
const P_SETUP := 210   # [setup:Dictionary]  the round: seed, layers, round, rounds, match
const P_TURN := 211    # [turn:int, player:int, limit:float, frames:PackedFloat32Array]  whose turn, its seconds, the tower to start from
const P_SNAP := 212    # [turn:int, seq:int, stage:int, sel:int, view:Vector2, strain:float, frames:PackedFloat32Array]  the turn-taker's stream, relayed
const P_FLOW := 213    # [phase:int, left:float]  PullServer.Phase and its seconds left (a turn's clock: -1 stopped)
const P_FELL := 214    # [turn:int, player:int, cause:int, block:int]  the tower fell (PullServer.CAUSE_*), first block down
const P_RESULTS := 215 # [rows:Array, final:bool]  rows in final order, see PullServer.result_rows
# Bluffline liar's dice (220-239; scripts/dice/). A Bluffline host's WELCOME
# state has game "dice" (DiceServer.state_for). Host-authoritative and
# turn-based: each peer is sent only its own dice until a call reveals all.
# Emotes and colours use EMOTE / EMOTED and LOOK / LOOK_SET.
# Client -> host
const D_BID := 220     # [round:int, qty:int, face:int]  only from the player in turn, for this round
const D_CALL := 221    # [round:int, kind:int]  DiceRules.Call: 0 liar, 1 spot on
# Host -> client
const D_STATE := 230   # [state:Dictionary]  per peer: the table (DiceServer.state_for), its own dice in "mine"
const D_FLOW := 231    # [phase:int, left:float, round:int, speed:float]  DiceServer.Phase and its seconds left
const D_ROLL := 232    # [round:int, counts:Array, mine:PackedInt32Array, starter:int]  per peer; counts [[id, dice], ...]
const D_TURN := 233    # [round:int, id:int, left:float]  whose move, and the seconds they have
const D_BIDDED := 234  # [round:int, id:int, qty:int, face:int]
const D_REVEAL := 235  # [reveal:Dictionary]  every cup lifted: all dice, the count, who lost (DiceServer._reveal)
const D_RESULTS := 236 # [rows:Array, match:int]  [id, name, color, bot, place, wins, good_calls, caught, bids, dice]
const D_NOTE := 237    # [kind:int, id:int, name:String]  DiceServer.NOTE_*: timed out, re-roll, took a bot's seat
# Slapline card slapping (240-259; scripts/slap/). A Slapline host's WELCOME
# state has game "slap". The host holds the deck and every hand; peers see
# only face-up cards and counts. Fairness rule: scripts/slap/slap_server.gd.
# Client -> host
const SL_SLAP := 240   # [flip:int, at:float]  the flip number on top of the slapper's screen, the slap's moment on the host clock (SlapClock)
const SL_SYNC := 241   # [client_t:float, rtt:float]  clock ping: own Net.now() and the best round trip so far
# Host -> client
const SL_CLOCK := 250  # [client_t:float, host_t:float]  the answer to SL_SYNC
const SL_SETUP := 251  # [setup:Dictionary]  a new deal: seats (ids in turn order), counts, rules, minutes, decks, match, turn, flip
const SL_FLIP := 252   # [flip:int, seat:int, card:int, host_t:float, left:int]  a card turned onto the pile; left: that hand's count
const SL_TAKE := 253   # [seat:int, flip:int, rule:int, count:int, react_ms:int, margin_ms:int, pile:int]  pile won (rule 0: kept, nobody could flip)
const SL_BURN := 254   # [seat:int, cards:int, left:int, reason:int]  cards from a hand face down under the pile (SlapServer.Burn)
const SL_SLAPPED := 255 # [seat:int, flip:int, result:int, react_ms:int]  a slap reached the host (SlapServer.Res)
const SL_FLOW := 256   # [phase:int, left:float]  SlapServer.Phase and its seconds left (sudden death: to the next cut)
const SL_OUT := 257    # [seat:int, place:int, reason:int]  SlapServer.Out
const SL_RESULTS := 258 # [rows:Array]  [id, name, color, place, cards, takes, wrong, best_ms, avg_ms, wins, bot, seat] by place
# Crownline climbing card game (260-279; scripts/president/). A Crownline
# host's WELCOME state has game "president". The host deals and rules every
# trick; each client is sent only its own hand (a 52-bit card mask).
# Client -> host
const PR_PLAY := 260   # [move:int, cards:int]  card mask for the move numbered `move` (0 = pass)
const PR_GIVE := 261   # [round:int, cards:int]  the cards a President / Vice hands back
const PR_LOOK := 262   # [color:int]  colour wish (-1 any), right after the welcome
const PR_READY := 263  # []  start now (warm-up, results)
const PR_TAUNT := 264  # [kind:int]  a quick table taunt
# Host -> client
const PR_SETUP := 270  # [setup:Dictionary]  seats, roster, round, rounds, roles, scores
const PR_FLOW := 271   # [phase:int, left:float]  PresServer.Phase and its seconds left
const PR_HAND := 272   # [cards:int, why:int]  to one player: its whole hand (PresServer.HAND_*)
const PR_TABLE := 273  # [state:Dictionary]  the public table: turn, trick, hand sizes, timer, swaps
const PR_EVENT := 274  # [kind:int, seat:int, cards:PackedInt32Array, arg:int]  PresServer.EV_* (plays, passes, swaps)
const PR_RESULTS := 275 # [rows:Array, final:bool]  rows in standing order
const PR_TAUNTED := 276 # [seat:int, kind:int]
# Edgeline sumo marbles (280-299; scripts/sumo/). A sumo host's WELCOME state
# has game "sumo"; like Dropline the host simulates every marble and clients
# predict their own, replaying unacknowledged inputs on each snapshot.
# Client -> host
const SU_INPUT := 280  # [seq:int, pushes:PackedFloat32Array]  60 Hz: the last few (x, z, buttons) triples, oldest first, ending at seq
const SU_LOOK := 281   # [color:int, pattern:int]  colour wish (-1 any) and marble pattern
# Host -> client
const SU_SNAP := 285   # [tick:int, round_time:float, rows:Array, pickup:Array]  30 Hz; rows: SumoServer.row() layout; pickup: [kind:int, x:float, y:float]
const SU_FLOW := 286   # [phase:int, left:float]  SumoServer.Phase and its seconds left
const SU_SETUP := 287  # [setup:Dictionary]  arena, seed, round, wins to take, spawn order
const SU_OUT := 288    # [id:int, by:int, place:int, time:float]  fell off (by: last knocker or -1)
const SU_ROUND := 289  # [winner:int, standings:Array, match_over:bool]  winner -1: a draw
const SU_RESULTS := 290 # [rows:Array]  the match podium
const SU_LOOK_SET := 291 # [id:int, color:int, pattern:int]
const SU_BUMP := 292   # [a:int, b:int, speed:float, rammer:int]  a hard knock (rammer -1: none)
const SU_BOING := 293  # [bumper:int, id:int]  a bumper flung a marble
const SU_DASH := 294   # [id:int]
# Puttline mini golf (300-319; scripts/golf/). A Puttline host's WELCOME
# state has game "golf". The host rolls every ball (balls knock each other),
# clients send their putts as angle and power and draw the host's snapshots.
# Client -> host
## A putt from rest on hole `hole_no` (0-based); `stroke` = strokes taken
## before it (a repeat is ignored).
const G_SHOT := 300    # [hole_no:int, stroke:int, angle:float, power:float]
const G_AIM := 301     # [seq:int, angle:float, power:float, charging:int]  10 Hz while aiming: others see the line
const G_LOOK := 302    # [color:int]  colour wish (-1 any), right after the welcome
# Host -> client
## rows: [id, pos:Vector2, z:float, state:int, strokes:int, aim:float, power:float, flags:int]
const G_SNAP := 310    # [seq:int, time:float, hole_time:float, rows:Array]  30 Hz
const G_FLOW := 311    # [phase:int, left:float, hurried:int]  GolfServer.Phase, its seconds left, clock cut
const G_SETUP := 312   # [setup:Dictionary]  plan (seed, generator version, hole entries), hole no, roster with scorecards
## GolfPhysics.Ev at host time `time` (clients play it when their view gets there).
const G_EVENT := 313   # [kind:int, id:int, arg:int, pos:Vector2, time:float]
const G_RESULTS := 314 # [rows:Array]  [id, name, color, bot, total, to_par, sunk] in final order
# Arcline artillery duel (320-339; scripts/artillery/). An Arcline host's
# WELCOME state has game "artillery". The host owns turns and terrain: it
# simulates each shot and sends its record (shell segments, timed blasts
# with their circle cuts, damage, falls); every peer replays it.
# Client -> host
const A_AIM := 320     # [seq:int, angle:float, power:float, shell:int, x:float]  ~15 Hz on your turn, and once more (reliable) as you fire; x: where you drove the cannon
const A_FIRE := 321    # [turn:int, angle:float, power:float, shell:int]  ArcSim.Shell
const A_LOOK := 322    # [color:int]  colour wish (-1 any), right after the welcome
# Host -> client
const A_SETUP := 330   # [setup:Dictionary]  roster, round, wins to take, match
const A_FLOW := 331    # [phase:int, left:float]  ArcServer.Phase and its seconds left
## A new round: terrain (seed, style, width, tops), cannons, wind, turn order.
const A_ROUND := 332   # [round:Dictionary]
## Whose turn, the wind, seconds to fire, the host's terrain and cannon rows,
## the sudden-death flood's surface (ArcSim.NO_TIDE: none yet), the mines and
## sentries on the field (ArcSim.prop_rows).
const A_TURN := 333    # [turn:int, seat:int, wind:float, left:float, tops:PackedFloat32Array, cannons:Array, tide:float, props:Array]
const A_AIMING := 334  # [seat:int, angle:float, power:float, shell:int, x:float]  the active cannon's aim, ~15 Hz
const A_SHOT := 335    # [turn:int, record:Dictionary]  ArcSim.fire's record
const A_RESULTS := 336 # [rows:Array]  [id, name, color, bot, wins, kills, damage] in final order

# Swerveline trail steering (360-379; scripts/swerve/). A Swerveline host's
# WELCOME state has game "swerve". The host steps every head and owns the
# trails; clients send only their steering and predict their own head.
# Client -> host
## 60 Hz: the last few turn values (-1 left .. 1 right), oldest first, the last one is `seq`.
const SW_INPUT := 360  # [seq:int, turns:PackedFloat32Array]
const SW_LOOK := 361   # [color:int]  colour wish (-1 any), right after the welcome
# Host -> client
const SW_SETUP := 370  # [setup:Dictionary]  round, match, target, arena (SwerveArena.describe), hash, slots (slot -> id)
const SW_FLOW := 371   # [phase:int, left:float]  SwerveServer.Phase and its seconds left
## 30 Hz, unreliable; rows: SwerveServer.head_row [slot, pos, ang, speed, turn, width, flags, ack, fx, burst]
const SW_SNAP := 372   # [tick:int, rows:Array]
## 30 Hz, reliable: only new trail points; pieces [slot, stroke, from, pts:PackedVector2Array, ticks:PackedInt32Array, width, closed, spirit]
const SW_TRAIL := 373  # [tick:int, pieces:Array]
## SwerveSim.Ev (crash: arg = what it hit, a slot, -2 wall, -3 obstacle, -4 left; orb take: arg = kind, last = orb id).
const SW_EVENT := 374  # [kind:int, slot:int, arg:int, pos:Vector2, tick:int]
const SW_ROSTER := 375 # [rows:Array]  [id, name, color, bot, score, wins, in_round, guest]
const SW_ROUND := 376  # [rows:Array, winner:int, match_over:bool]  rows [id, round points, total, place]
const SW_RESULTS := 377 # [rows:Array]  [id, name, color, bot, score, wins, crashes, champion] in final order

# Frontline tactical card game (380-399; scripts/frontline/). A Frontline
# host's WELCOME state has game "frontline". The host owns every deck and
# hand and resolves each turn; a table is one or more 1v1 duels side by side.
# Client -> host
const FR_PLAY := 380     # [step:int, card_idx:int, row:int, target_seat:int, target_uid:int]  card_idx -1 = pass
const FR_MULLIGAN := 381 # [mask:int]  bitmask of hand indices to redraw (0 = keep)
const FR_DECK := 382     # [deck:int]  preferred faction 0..3 (-1 = random)
const FR_LOOK := 383     # [color:int]  colour wish (-1 any), right after the welcome
const FR_READY := 384    # []  skip warm-up / round-end / results
const FR_DRAFT := 385    # [idx:int]  the offered card to take between rounds
const FR_ASK := 386      # [what:int, a:int, b:int]  campaign: FrontWarServer.Ask
# Host -> client
const FR_SETUP := 390    # [setup:Dictionary]  seats, roster, round, rounds, match
const FR_FLOW := 391     # [phase:int, left:float]  FrontServer.Phase and its seconds left
const FR_HAND := 392     # [hand:Array, deck_left:int, discard:Array, why:int]  private to one player
const FR_STATE := 393    # [state:Dictionary]  public table: boards, energy, scores, crowns, step, timer
const FR_EVENT := 394    # [events:Array]  turn resolution events for animations, vfx and log
const FR_RESULTS := 395  # [rows:Array, final:bool]  rows in standing order
const FR_OFFER := 396    # [cards:Array]  private: card ids to pick one from (empty = picked)
const FR_WAR := 397      # [war:Dictionary]  the campaign, its map and votes, and this player's own reward, deck, gold and stall
const FR_PING := 398     # [by_seat:int, seat:int, uid:int, row:int]  campaign: a hero points at something
const FR_BAND := 399     # [hands:Array]  campaign: the cards every hero holds, by seat
const FR_PLAN := 400     # [by_seat:int, card:int, seat:int, uid:int, row:int]  campaign: the card a hero is about to play (-1 none) and where (row -1: open)

# Feudline (401-419; 400 is Frontline's). The host runs the war (scripts/feud/feud_host.gd); the others get what their team sees.
# Client -> host
const F_ORDER := 401     # [op:int, ids:PackedFloat32Array, at:Vector2, n:int, flags:int, line:PackedFloat32Array]  FeudOrders.message
const F_SEAT := 402      # [seat:int]  lobby: sit here
const F_MARK := 403      # [at:Vector2]  shows a place to the allies
# Host -> client
const F_LOBBY := 410     # [lobby:Dictionary]  FeudHost.lobby(): on every change; live false while a war is on: back to the lobby
const F_START := 411     # [setup:Dictionary]  valley, lands, fog and who sits where; the war begins
const F_STEP := 412      # [tick:int, men:PackedByteArray, rest:Array]  10 Hz, reliable; FeudWire.Sender
const F_OVER := 413      # [winner:int, report:Dictionary]  the winning team, both teams' history and every realm's sums
const F_MARKED := 414    # [at:Vector2, seat:int]

# Beltline (420-439; scripts/belt/). A Beltline host's WELCOME state has game
# "belt". Every peer runs the same whole-number BeltSim; the host sends each
# tick's commands, and the full state to whoever joins or has drifted.
# Client -> host
const BL_CMD := 420    # [op:int, a:int, b:int, c:int, d:int, data:PackedFloat32Array]  BeltSim.Op; data: a LINE's x, y, dir, kind
const BL_MOVE := 421   # [at:Vector2]  where your drone heads (sub-units), ~15 Hz unreliable
const BL_SEAT := 422   # [team:int]  lobby: which side you want
const BL_RESYNC := 423 # [tick:int]  my sum differs, or I missed a tick: send everything
# Host -> client
const BL_LOBBY := 430  # [info:Dictionary]  BeltServer.lobby(): who, which side, phase, mode, skill
const BL_STATE := 431  # [state:PackedByteArray]  BeltSim.pack(): a new war, or the answer to BL_RESYNC
const BL_TICK := 432   # [tick:int, cmds:Array, sum:int]  20 Hz reliable; sum: BeltSim.checksum() after it (0: not this time)
const BL_END := 433    # [report:Dictionary]  winner, seconds, stats

const FROM_CLIENT := [HELLO, STATE, SHOT, THROW, BYE, PING, RELOAD, HIT,
	VOTE, LOOK, EMOTE, R_STATE, R_GRAB, R_USE, R_HIT, R_VOTE, R_LOOK, R_HORN,
	T_STATE, T_EVENT,
	K_STATE, K_LOOK,
	M_STATE, M_CHECK, M_FALL, M_FINISH,
	MB_INPUT, MB_LOOK,
	P_PICK, P_READY,
	S_STATE, S_PLACED, S_CLEAN, S_FALL, S_CURSE, S_FINISH, S_LOOK,
	P_PULL, P_DONE,
	D_BID, D_CALL,
	SL_SLAP, SL_SYNC,
	PR_PLAY, PR_GIVE, PR_LOOK, PR_READY, PR_TAUNT,
	SU_INPUT, SU_LOOK,
	G_SHOT, G_AIM, G_LOOK,
	A_AIM, A_FIRE, A_LOOK,
	SW_INPUT, SW_LOOK,
	FR_PLAY, FR_MULLIGAN, FR_DECK, FR_LOOK, FR_READY, FR_DRAFT, FR_ASK,
	F_ORDER, F_SEAT, F_MARK,
	BL_CMD, BL_MOVE, BL_SEAT, BL_RESYNC]

const SCHEMA := {
	HELLO: [TYPE_INT, TYPE_STRING],
	STATE: [TYPE_INT, TYPE_INT, TYPE_VECTOR2, TYPE_FLOAT, TYPE_INT, TYPE_INT],
	SHOT: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_VECTOR2, TYPE_PACKED_FLOAT32_ARRAY],
	THROW: [TYPE_INT, TYPE_INT, TYPE_VECTOR2, TYPE_VECTOR2],
	BYE: [],
	PING: [],
	RELOAD: [TYPE_INT, TYPE_INT],
	WELCOME: [TYPE_INT, TYPE_INT, TYPE_DICTIONARY],
	REFUSE: [TYPE_STRING],
	SNAP: [TYPE_INT, TYPE_FLOAT, TYPE_ARRAY, TYPE_FLOAT],
	JOINED: [TYPE_INT, TYPE_STRING, TYPE_INT, TYPE_BOOL],
	LEFT: [TYPE_INT],
	SHOT_FX: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_VECTOR2, TYPE_PACKED_FLOAT32_ARRAY, TYPE_INT],
	DAMAGE: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT],
	KILL: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_VECTOR2],
	RESPAWN: [TYPE_INT, TYPE_INT, TYPE_VECTOR2],
	LOADOUT: [TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_INT, TYPE_INT],
	PICKUP: [TYPE_INT, TYPE_BOOL, TYPE_INT],
	PROP: [TYPE_INT, TYPE_INT, TYPE_BOOL],
	GRENADE: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_VECTOR2, TYPE_VECTOR2],
	EXPLODE: [TYPE_VECTOR2, TYPE_FLOAT, TYPE_INT, TYPE_INT],
	MATCH: [TYPE_INT, TYPE_FLOAT, TYPE_INT, TYPE_INT],
	CORRECT: [TYPE_INT, TYPE_VECTOR2],
	HIT: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_VECTOR2],
	POWER: [TYPE_INT, TYPE_INT, TYPE_FLOAT, TYPE_FLOAT],
	PAD: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_BOOL, TYPE_FLOAT, TYPE_INT],
	MODE: [TYPE_DICTIONARY],
	KILL_EVENT: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT],
	TEAM: [TYPE_INT, TYPE_INT, TYPE_INT],
	MODE_EVENT: [TYPE_INT, TYPE_INT, TYPE_INT],
	FLOW: [TYPE_INT, TYPE_FLOAT],
	RESULTS: [TYPE_INT, TYPE_ARRAY],
	VOTES: [TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_INT32_ARRAY],
	MAP: [TYPE_STRING, TYPE_STRING],
	LOOK_SET: [TYPE_INT, TYPE_INT, TYPE_INT],
	EMOTED: [TYPE_INT, TYPE_INT],
	VOTE: [TYPE_INT],
	LOOK: [TYPE_INT, TYPE_INT],
	EMOTE: [TYPE_INT],
	R_STATE: [TYPE_INT, TYPE_VECTOR2, TYPE_FLOAT, TYPE_VECTOR2, TYPE_FLOAT, TYPE_INT],
	R_GRAB: [TYPE_INT],
	R_USE: [TYPE_INT, TYPE_VECTOR2, TYPE_FLOAT],
	R_HIT: [TYPE_INT],
	R_VOTE: [TYPE_INT],
	R_LOOK: [TYPE_INT, TYPE_INT, TYPE_INT],
	R_HORN: [TYPE_INT],
	R_SNAP: [TYPE_INT, TYPE_FLOAT, TYPE_ARRAY, TYPE_FLOAT],
	R_FLOW: [TYPE_INT, TYPE_FLOAT],
	R_SETUP: [TYPE_DICTIONARY],
	R_LAP: [TYPE_INT, TYPE_INT, TYPE_FLOAT, TYPE_FLOAT],
	R_FINISH: [TYPE_INT, TYPE_INT, TYPE_FLOAT, TYPE_FLOAT],
	R_RESULTS: [TYPE_ARRAY, TYPE_ARRAY],
	R_BOX: [TYPE_INT, TYPE_BOOL, TYPE_INT],
	R_ITEM: [TYPE_INT],
	R_FX: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_VECTOR2, TYPE_FLOAT, TYPE_INT],
	R_SPIN: [TYPE_INT, TYPE_INT, TYPE_INT],
	R_GONE: [TYPE_INT, TYPE_VECTOR2],
	R_VOTES: [TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_INT64_ARRAY],
	R_LOOK_SET: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT],
	R_HONK: [TYPE_INT, TYPE_INT],
	R_OUT: [TYPE_INT, TYPE_INT],
	T_STATE: [TYPE_INT, TYPE_VECTOR2, TYPE_VECTOR2, TYPE_INT, TYPE_INT, TYPE_FLOAT],
	T_EVENT: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_VECTOR2],
	T_SNAP: [TYPE_INT, TYPE_FLOAT, TYPE_ARRAY, TYPE_FLOAT],
	T_FLOW: [TYPE_INT, TYPE_FLOAT],
	T_SETUP: [TYPE_DICTIONARY],
	T_SCORE: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT],
	T_RESULTS: [TYPE_ARRAY],
	K_STATE: [TYPE_INT, TYPE_FLOAT, TYPE_FLOAT, TYPE_INT],
	K_LOOK: [TYPE_INT],
	K_SNAP: [TYPE_INT, TYPE_FLOAT, TYPE_ARRAY, TYPE_ARRAY, TYPE_ARRAY, TYPE_FLOAT],
	K_FLOW: [TYPE_INT, TYPE_FLOAT],
	K_SETUP: [TYPE_DICTIONARY],
	K_EVENT: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_VECTOR2, TYPE_FLOAT],
	K_RESULTS: [TYPE_ARRAY],
	M_STATE: [TYPE_INT, TYPE_VECTOR2, TYPE_VECTOR2, TYPE_INT, TYPE_FLOAT],
	M_CHECK: [TYPE_INT, TYPE_FLOAT],
	M_FALL: [TYPE_INT],
	M_FINISH: [TYPE_FLOAT],
	M_SNAP: [TYPE_FLOAT, TYPE_ARRAY],
	M_FLOW: [TYPE_INT, TYPE_FLOAT],
	M_SETUP: [TYPE_DICTIONARY],
	M_CP: [TYPE_INT, TYPE_INT, TYPE_FLOAT],
	M_FINISHED: [TYPE_INT, TYPE_FLOAT],
	M_RESULTS: [TYPE_ARRAY, TYPE_BOOL],
	M_RESET: [TYPE_INT, TYPE_INT],
	M_FELL: [TYPE_INT, TYPE_INT],
	MB_INPUT: [TYPE_INT, TYPE_PACKED_FLOAT32_ARRAY],
	MB_LOOK: [TYPE_INT, TYPE_INT],
	MB_SNAP: [TYPE_INT, TYPE_FLOAT, TYPE_ARRAY],
	MB_FLOW: [TYPE_INT, TYPE_FLOAT],
	MB_SETUP: [TYPE_DICTIONARY],
	MB_CHECK: [TYPE_INT, TYPE_INT, TYPE_FLOAT],
	MB_FINISH: [TYPE_INT, TYPE_INT, TYPE_FLOAT],
	MB_RESULTS: [TYPE_ARRAY, TYPE_ARRAY, TYPE_BOOL],
	MB_FALL: [TYPE_INT, TYPE_INT],
	MB_LOOK_SET: [TYPE_INT, TYPE_INT, TYPE_INT],
	MB_BUMP: [TYPE_INT, TYPE_INT, TYPE_FLOAT],
	P_PICK: [TYPE_STRING],
	P_READY: [TYPE_INT],
	P_STATE: [TYPE_DICTIONARY],
	P_GO: [TYPE_STRING],
	P_PAUSE: [TYPE_INT, TYPE_STRING],
	S_STATE: [TYPE_INT, TYPE_PACKED_FLOAT32_ARRAY, TYPE_FLOAT, TYPE_INT],
	S_PLACED: [TYPE_INT],
	S_CLEAN: [TYPE_INT],
	S_FALL: [TYPE_INT],
	S_CURSE: [TYPE_INT],
	S_FINISH: [TYPE_FLOAT],
	S_LOOK: [TYPE_INT],
	S_TOWER: [TYPE_INT, TYPE_INT, TYPE_PACKED_FLOAT32_ARRAY, TYPE_INT],
	S_FLOW: [TYPE_INT, TYPE_FLOAT],
	S_SETUP: [TYPE_DICTIONARY],
	S_BOARD: [TYPE_ARRAY],
	S_CURSED: [TYPE_INT, TYPE_INT, TYPE_INT],
	S_FINISHED: [TYPE_INT, TYPE_INT, TYPE_FLOAT],
	S_RESULTS: [TYPE_ARRAY, TYPE_BOOL],
	S_OUT: [TYPE_INT],
	S_REJECT: [TYPE_INT, TYPE_INT],
	S_COLOR: [TYPE_INT, TYPE_INT],
	P_PULL: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_VECTOR2, TYPE_FLOAT, TYPE_PACKED_FLOAT32_ARRAY],
	P_DONE: [TYPE_INT, TYPE_INT, TYPE_PACKED_FLOAT32_ARRAY],
	P_SETUP: [TYPE_DICTIONARY],
	P_TURN: [TYPE_INT, TYPE_INT, TYPE_FLOAT, TYPE_PACKED_FLOAT32_ARRAY],
	P_SNAP: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_VECTOR2, TYPE_FLOAT, TYPE_PACKED_FLOAT32_ARRAY],
	P_FLOW: [TYPE_INT, TYPE_FLOAT],
	P_FELL: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT],
	P_RESULTS: [TYPE_ARRAY, TYPE_BOOL],
	D_BID: [TYPE_INT, TYPE_INT, TYPE_INT],
	D_CALL: [TYPE_INT, TYPE_INT],
	D_STATE: [TYPE_DICTIONARY],
	D_FLOW: [TYPE_INT, TYPE_FLOAT, TYPE_INT, TYPE_FLOAT],
	D_ROLL: [TYPE_INT, TYPE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_INT],
	D_TURN: [TYPE_INT, TYPE_INT, TYPE_FLOAT],
	D_BIDDED: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT],
	D_REVEAL: [TYPE_DICTIONARY],
	D_RESULTS: [TYPE_ARRAY, TYPE_INT],
	D_NOTE: [TYPE_INT, TYPE_INT, TYPE_STRING],
	SL_SLAP: [TYPE_INT, TYPE_FLOAT],
	SL_SYNC: [TYPE_FLOAT, TYPE_FLOAT],
	SL_CLOCK: [TYPE_FLOAT, TYPE_FLOAT],
	SL_SETUP: [TYPE_DICTIONARY],
	SL_FLIP: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_FLOAT, TYPE_INT],
	SL_TAKE: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT],
	SL_BURN: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT],
	SL_SLAPPED: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT],
	SL_FLOW: [TYPE_INT, TYPE_FLOAT],
	SL_OUT: [TYPE_INT, TYPE_INT, TYPE_INT],
	SL_RESULTS: [TYPE_ARRAY],
	PR_PLAY: [TYPE_INT, TYPE_INT],
	PR_GIVE: [TYPE_INT, TYPE_INT],
	PR_LOOK: [TYPE_INT],
	PR_READY: [],
	PR_TAUNT: [TYPE_INT],
	PR_SETUP: [TYPE_DICTIONARY],
	PR_FLOW: [TYPE_INT, TYPE_FLOAT],
	PR_HAND: [TYPE_INT, TYPE_INT],
	PR_TABLE: [TYPE_DICTIONARY],
	PR_EVENT: [TYPE_INT, TYPE_INT, TYPE_PACKED_INT32_ARRAY, TYPE_INT],
	PR_RESULTS: [TYPE_ARRAY, TYPE_BOOL],
	PR_TAUNTED: [TYPE_INT, TYPE_INT],
	SU_INPUT: [TYPE_INT, TYPE_PACKED_FLOAT32_ARRAY],
	SU_LOOK: [TYPE_INT, TYPE_INT],
	SU_SNAP: [TYPE_INT, TYPE_FLOAT, TYPE_ARRAY, TYPE_ARRAY],
	SU_FLOW: [TYPE_INT, TYPE_FLOAT],
	SU_SETUP: [TYPE_DICTIONARY],
	SU_OUT: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_FLOAT],
	SU_ROUND: [TYPE_INT, TYPE_ARRAY, TYPE_BOOL],
	SU_RESULTS: [TYPE_ARRAY],
	SU_LOOK_SET: [TYPE_INT, TYPE_INT, TYPE_INT],
	SU_BUMP: [TYPE_INT, TYPE_INT, TYPE_FLOAT, TYPE_INT],
	SU_BOING: [TYPE_INT, TYPE_INT],
	SU_DASH: [TYPE_INT],
	G_SHOT: [TYPE_INT, TYPE_INT, TYPE_FLOAT, TYPE_FLOAT],
	G_AIM: [TYPE_INT, TYPE_FLOAT, TYPE_FLOAT, TYPE_INT],
	G_LOOK: [TYPE_INT],
	G_SNAP: [TYPE_INT, TYPE_FLOAT, TYPE_FLOAT, TYPE_ARRAY],
	G_FLOW: [TYPE_INT, TYPE_FLOAT, TYPE_INT],
	G_SETUP: [TYPE_DICTIONARY],
	G_EVENT: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_VECTOR2, TYPE_FLOAT],
	G_RESULTS: [TYPE_ARRAY],
	A_AIM: [TYPE_INT, TYPE_FLOAT, TYPE_FLOAT, TYPE_INT, TYPE_FLOAT],
	A_FIRE: [TYPE_INT, TYPE_FLOAT, TYPE_FLOAT, TYPE_INT],
	A_LOOK: [TYPE_INT],
	A_SETUP: [TYPE_DICTIONARY],
	A_FLOW: [TYPE_INT, TYPE_FLOAT],
	A_ROUND: [TYPE_DICTIONARY],
	A_TURN: [TYPE_INT, TYPE_INT, TYPE_FLOAT, TYPE_FLOAT, TYPE_PACKED_FLOAT32_ARRAY, TYPE_ARRAY, TYPE_FLOAT, TYPE_ARRAY],
	A_AIMING: [TYPE_INT, TYPE_FLOAT, TYPE_FLOAT, TYPE_INT, TYPE_FLOAT],
	A_SHOT: [TYPE_INT, TYPE_DICTIONARY],
	A_RESULTS: [TYPE_ARRAY],
	SW_INPUT: [TYPE_INT, TYPE_PACKED_FLOAT32_ARRAY],
	SW_LOOK: [TYPE_INT],
	SW_SETUP: [TYPE_DICTIONARY],
	SW_FLOW: [TYPE_INT, TYPE_FLOAT],
	SW_SNAP: [TYPE_INT, TYPE_ARRAY],
	SW_TRAIL: [TYPE_INT, TYPE_ARRAY],
	SW_EVENT: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_VECTOR2, TYPE_INT],
	SW_ROSTER: [TYPE_ARRAY],
	SW_ROUND: [TYPE_ARRAY, TYPE_INT, TYPE_BOOL],
	SW_RESULTS: [TYPE_ARRAY],
	FR_PLAY: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT],
	FR_MULLIGAN: [TYPE_INT],
	FR_DECK: [TYPE_INT],
	FR_LOOK: [TYPE_INT],
	FR_READY: [],
	FR_DRAFT: [TYPE_INT],
	FR_ASK: [TYPE_INT, TYPE_INT, TYPE_INT],
	FR_SETUP: [TYPE_DICTIONARY],
	FR_FLOW: [TYPE_INT, TYPE_FLOAT],
	FR_HAND: [TYPE_ARRAY, TYPE_INT, TYPE_ARRAY, TYPE_INT],
	FR_STATE: [TYPE_DICTIONARY],
	FR_EVENT: [TYPE_ARRAY],
	FR_RESULTS: [TYPE_ARRAY, TYPE_BOOL],
	FR_OFFER: [TYPE_ARRAY],
	FR_WAR: [TYPE_DICTIONARY],
	FR_PING: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT],
	FR_BAND: [TYPE_ARRAY],
	FR_PLAN: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT],
	F_ORDER: [TYPE_INT, TYPE_PACKED_FLOAT32_ARRAY, TYPE_VECTOR2, TYPE_INT, TYPE_INT, TYPE_PACKED_FLOAT32_ARRAY],
	F_SEAT: [TYPE_INT],
	F_MARK: [TYPE_VECTOR2],
	F_LOBBY: [TYPE_DICTIONARY],
	F_START: [TYPE_DICTIONARY],
	F_STEP: [TYPE_INT, TYPE_PACKED_BYTE_ARRAY, TYPE_ARRAY],
	F_OVER: [TYPE_INT, TYPE_DICTIONARY],
	F_MARKED: [TYPE_VECTOR2, TYPE_INT],
	BL_CMD: [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_PACKED_FLOAT32_ARRAY],
	BL_MOVE: [TYPE_VECTOR2],
	BL_SEAT: [TYPE_INT],
	BL_RESYNC: [TYPE_INT],
	BL_LOBBY: [TYPE_DICTIONARY],
	BL_STATE: [TYPE_PACKED_BYTE_ARRAY],
	BL_TICK: [TYPE_INT, TYPE_ARRAY, TYPE_INT],
	BL_END: [TYPE_DICTIONARY],
}

## Snapshot player row: [id, pos, aim, weapon, flags, hp, armor]
const ROW_SIZE := 7
## Snapshot/state flags.
const FLAG_ALIVE := 1
const FLAG_DASH := 2
const FLAG_RELOAD := 4
## Flying from a jump pad to its landing (Traversal).
const FLAG_AIR := 8
## Charging the sniper (laser shown to everyone).
const FLAG_CHARGE := 16
## A 3+ kill streak: a bounty, visible to everyone through fog (game modes).
const FLAG_BOUNTY := 32
## Spawn shield up (host-set): takes no damage.
const FLAG_SHIELD := 64
## Holds a power-up (host-set): aura, always in every snapshot.
const FLAG_POWER := 128
## The FFA / Gun Game / King of the Hill leader: wears the crown (game modes).
const FLAG_LEADER := 256

## Matches `msg` against the schema of its kind. Floats also accept ints
## (var_to_bytes keeps whole floats as floats, but be lenient).
static func valid(msg: Variant) -> bool:
	if not msg is Array:
		return false
	var a: Array = msg
	if a.is_empty() or typeof(a[0]) != TYPE_INT or not SCHEMA.has(a[0]):
		return false
	var fields: Array = SCHEMA[a[0]]
	if a.size() != fields.size() + 1:
		return false
	for i in range(fields.size()):
		var want: int = fields[i]
		var got := typeof(a[i + 1])
		if got == want:
			continue
		if want == TYPE_FLOAT and got == TYPE_INT:
			continue
		return false
	for i in range(1, a.size()):
		var v: Variant = a[i]
		if (v is float and not is_finite(v)) or (v is Vector2 and not (v as Vector2).is_finite()):
			return false
		if v is PackedFloat32Array:
			# Pellet angles: a NaN would fly (and burst) nowhere on every peer.
			for f: float in v:
				if not is_finite(f):
					return false
	return true

static func encode(msg: Array) -> PackedByteArray:
	return var_to_bytes(msg)

## Every message is an encoded Array: anything else is junk, dropped before
## decoding (the decoder logs an engine error for each malformed buffer).
static func framed(bytes: PackedByteArray) -> bool:
	return bytes.size() >= 8 and (bytes.decode_u32(0) & 0xFF) == TYPE_ARRAY

## var_to_bytes header flag: a 64-bit int or float follows.
const _FLAG_64 := 1 << 16

## Host: the exact byte layout of a client message (var_to_bytes of an
## untyped Array of ints, floats, strings, Vector2s and float arrays, the
## only field types FROM_CLIENT kinds use), checked before decoding, so a
## forged buffer (an object, a bad length, broken UTF-8) is dropped quietly
## instead of making the decoder log an error.
static func client_layout(b: PackedByteArray) -> bool:
	var n := b.size()
	if n < 8 or n % 4 != 0 or b.decode_u32(0) != TYPE_ARRAY:
		return false
	var count := b.decode_u32(4)
	if count > 16:
		return false
	var at := 8
	for i in range(count):
		if at + 4 > n:
			return false
		var head := b.decode_u32(at)
		at += 4
		var size := 0
		match head:
			TYPE_INT, TYPE_FLOAT, TYPE_INT | _FLAG_64, TYPE_FLOAT | _FLAG_64, TYPE_VECTOR2:
				size = 8 if head == TYPE_VECTOR2 or head & _FLAG_64 else 4
			TYPE_STRING, TYPE_PACKED_FLOAT32_ARRAY:
				if at + 4 > n:
					return false
				var length := b.decode_u32(at)
				at += 4
				if length > n:
					return false
				if head == TYPE_STRING:
					if at + length > n or not _utf8(b, at, length):
						return false
					size = (length + 3) & ~3
				else:
					size = length * 4
			_:
				return false
		at += size
		if at > n:
			return false
	return at == n

## Well-formed UTF-8 (what the decoder accepts without complaint).
static func _utf8(b: PackedByteArray, from: int, length: int) -> bool:
	var i := from
	var end := from + length
	while i < end:
		var c := b[i]
		var more := 0
		var lo := 0x80
		var hi := 0xBF
		if c < 0x80:
			i += 1
			continue
		elif c >= 0xC2 and c <= 0xDF:
			more = 1
		elif c >= 0xE0 and c <= 0xEF:
			more = 2
			lo = 0xA0 if c == 0xE0 else 0x80
			hi = 0x9F if c == 0xED else 0xBF
		elif c >= 0xF0 and c <= 0xF4:
			more = 3
			lo = 0x90 if c == 0xF0 else 0x80
			hi = 0x8F if c == 0xF4 else 0xBF
		else:
			return false
		if i + more >= end:
			return false
		for k in range(1, more + 1):
			var cc := b[i + k]
			if (k == 1 and (cc < lo or cc > hi)) or (k > 1 and (cc < 0x80 or cc > 0xBF)):
				return false
		i += more + 1
	return true

## The message in `bytes`, or null when it does not decode (objects are
## never decoded). Check `framed` first.
static func decode(bytes: PackedByteArray) -> Variant:
	if not framed(bytes):
		return null
	return bytes_to_var(bytes)
