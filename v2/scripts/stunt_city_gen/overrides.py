"""Hand tweaks to generated entries, applied as layout.json is written. Keys are entry ids: the node names
StuntCityLayout gives what it builds (click one in Godot, copy its name). None deletes the entry; a dict
replaces those fields (Godot coordinates: x, y, z, rot in degrees). Building pads stay where they were
generated. New props go under the level's HandPlaced node instead."""

OVERRIDES = {
}
