package game

MAX_PARTICLES :: 6000
MAX_SHAKE     :: 25

GRID_SIZE        :: 7
ROOM_COUNT       :: 12
ROOM_HALF        :: Vec2{800, 500}
CELL_SPACING     :: Vec2{2000, 1400} // must exceed ROOM_HALF * 2 to leave room for corridors
DOOR_HALF        :: 90
CORRIDOR_OVERLAP :: 120 // must exceed twice the largest radius that crosses a doorway
ENTER_INSET      :: 140 // must exceed the player radius so sealing never leaves the player in a doorway
SPAWN_MIN_DIST   :: 350

PLAYER_MAX_HP       :: 100
PLAYER_SPEED        :: 340
PLAYER_BULLET_SPEED :: 950
FIRE_INTERVAL       :: 0.09
DASH_SPEED          :: 1100
DASH_TIME           :: 0.16
DASH_COOLDOWN       :: 0.9
INVULN_TIME         :: 0.7

SPAWN_TELEGRAPH :: 0.9
HEAL_AMOUNT     :: 20
PICKUP_LIFETIME :: 10

RETRY_CONFIRM_TIME :: 2.0

GOD_DAMAGE_MULT :: 100

FLOOR_CLEAR_DELAY  :: 2.0 // lets the boss explosion play out before the upgrade screen covers it
FLOOR_HEAL         :: 0.3 // fraction of max HP restored on reaching a new floor
FLOOR_HP_SCALE     :: 0.4
FLOOR_DAMAGE_SCALE :: 0.2
UPGRADE_CHOICES    :: 3
UPGRADE_INPUT_LOCK :: 0.5
MULTISHOT_SPREAD   :: 0.12

COL_PLAYER  :: Color{0.2, 0.95, 1.0, 1}
COL_BULLET  :: Color{0.7, 1.0, 1.0, 1}
COL_CHASER  :: Color{1.0, 0.2, 0.45, 1}
COL_SHOOTER :: Color{1.0, 0.6, 0.1, 1}
COL_TANK    :: Color{0.7, 0.35, 1.0, 1}
COL_BOSS    :: Color{1.0, 0.9, 0.2, 1}
COL_HEAL    :: Color{0.3, 1.0, 0.4, 1}
COL_WHITE   :: Color{1, 1, 1, 1}
COL_UI_DIM  :: Color{0.7, 0.8, 1, 1}
