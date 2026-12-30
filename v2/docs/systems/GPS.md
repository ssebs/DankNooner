# GPS

Waypoint routing and the simplified map it's drawn on. Client-side only, nothing is synced.

- [How it works](#how-it-works)
- [The graph](#the-graph)
- [The search](#the-search)
- [Picking the lanes](#picking-the-lanes)
- [From lanes to a line](#from-lanes-to-a-line)
- [Following the route](#following-the-route)
- [The drawn map](#the-drawn-map)
- [Tunables](#tunables)
- [Limits](#limits)

## How it works

```
click on the full map
  -> Minimap._toggle_waypoint()    screen position -> world position
  -> GpsRoute.set_waypoint()       snaps it to the nearest road
  -> TrafficRouter.find_route()    A* over the lanes -> smoothed points
  -> GpsRoute (a Line2D)           shows the points, tracks progress, reroutes
```

| File | Owns |
| --- | --- |
| `levels/components/traffic/traffic_router.gd` | The graph, the search, smoothing |
| `player/controllers/minimap/gps_route.gd` | The waypoint, the line, arriving and rerouting |
| `levels/components/traffic/map_baker.gd` | Bakes the map texture in the editor |
| `player/controllers/minimap/map_drawing.gd` | Shows that texture under the route |
| `player/controllers/minimap/map_ground.gdshader` | Map colors and the road glow |
| `player/controllers/minimap/minimap.gd` | Input, markers, choosing drawn map or camera |

Waypoints are free roam only: events bring their own checkpoints, so starting one clears it.

## The graph

The GPS has no road data of its own. It reads the `TrafficNetworkData` that ambient traffic drives on
(see [Traffic Network](./Architecture.md#traffic-network)), so re-baking traffic updates the GPS too.

- **Node:** one lane, either a stretch of road or a turn through an intersection.
- **Edges:** `successors` (drive on into the next lane) and `neighbors` (change lanes). All one-way.

`neighbors` are required. Left turns leave from the inner lane and right turns from the outer one, so
without lane changes the inner and outer lanes never connect and part of the city is unreachable.

## The search

`TrafficRouter` extends Godot's `AStar3D`. A* always continues from the lane with the lowest

```
cost so far + estimated cost to the goal
```

- **Cost so far** is ours, in `_compute_cost()`: the length of the lane being entered, or only the
  sideways gap for a lane change, because that stretch of road is already paid for.
- **The estimate** is Godot's default, the straight line between two points. Each lane's point sits at
  its end, where the next lane begins. A road is never shorter than a straight line, so the estimate
  never overshoots and the result is still the shortest route.

With no estimate this would be Dijkstra: the same route, but more lanes checked on the way.

## Picking the lanes

A* goes from lane to lane, so both ends have to become lanes first.

- **Start:** the nearest lane. If it runs against the way the rider faces, the opposite lane is used.
- **Goal:** both directions of the road are tried and the shorter route wins. With only one, the route
  could ride past the waypoint, U-turn and come back.

## From lanes to a line

1. **Drop lanes left sideways.** A lane and its neighbor cover the same road, so only the last is drawn.
2. **Cut the ends** at the rider and at the waypoint, since A* returns whole lanes.
3. **Smooth** with a moving average, which spreads a lane change's sideways step into a drift. The
   window shrinks toward both ends so they stay put.

## Following the route

`GpsRoute.track()` runs every frame and only searches again when it has to.

- **Progress:** finds the nearest route point a short way ahead and drops everything behind it. It
  doesn't look at the whole route, so one that crosses itself can't skip ahead.
- **Off the line:** past `reroute_distance` it searches again, at most once per `reroute_interval`.
- **Arrived:** within `arrive_distance` the waypoint clears.

## The drawn map

On levels with a baked `TrafficNetwork`, `MapDrawing` replaces the minimap's camera render with one
texture on a `Sprite2D`. The `TrafficNetwork`'s **Bake** button saves it as `<level>_map.res` next to the
lanes, so nothing is worked out at load. Press Bake again after changing terrain, roads or buildings: the
stale-bake warning only watches the traffic nodes.

`MapBaker` casts a ray down for each texel, and what it hits decides the channel:

- **Road (blue):** the `road` layer, plus every traffic lane, as not all asphalt is on that layer.
- **Land (red):** any other collider.
- **Water (none):** no hit, or a hit below a water mesh. Water is any wide mesh on render layer 2 with no
  collision.
- **Buildings (green):** the footprint of each tall, upright mesh on render layer 2. Event props are left out.

The shader colors the channels (`MAP_*` in `UtilsConstants`). Only roads glow, and only outwards, so the
neon keeps dark space around it.

The minimap's camera stays, not rendering, because blips, clicks and the drawing all use it to convert
between world and map positions.

Levels without a network keep the camera render and have no GPS.

## Tunables

| Name | Where | Effect |
| --- | --- | --- |
| `arrive_distance` | `GpsRoute` | How close counts as arriving |
| `reroute_distance` | `GpsRoute` | How far off the line triggers a new search |
| `reroute_interval` | `GpsRoute` | Least time between those searches |
| `width` | `GpsRoute` | Line width in world metres, so it scales with zoom |
| `click_slop` | `Minimap` | Mouse travel that turns a click into a pan |
| `SMOOTH_SAMPLES` | `TrafficRouter` | Higher is smoother, but cuts corners more |
| `SAME_ROAD` | `TrafficRouter` | How far apart two directions can be and still count as one road |
| `line_radius`, `glow_radius`, `glow_strength` | `map_ground.gdshader` | Width of the road edge, reach and brightness of its glow |
| `CELL` | `MapBaker` | Metres per texel. Smaller is sharper, but bakes slower |
| `LANE_RADIUS` | `MapBaker` | How wide each lane is drawn |
| `BUILDING_MIN_HEIGHT`, `BUILDING_MIN_WIDTH`, `BUILDING_MAX_WIDTH` | `MapBaker` | Which meshes count as buildings |

## Limits

- Only roads with traffic are routed. Other roads are only drawn.
- Routes obey traffic direction and only U-turn at dead ends, so a missed turn can go round the block.
- A waypoint just behind the rider can have no legal route. The marker stays, with no line.
- The search runs on the main thread, so setting a waypoint or rerouting can cost a frame.

Tests: `tests/unit/test_traffic_router.gd`.
