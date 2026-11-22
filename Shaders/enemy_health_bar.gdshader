shader_type spatial;
render_mode unshaded;

// World-space enemy health bar: a single quad that draws a red fill
// over a translucent dark backing.
//
// The fill is cropped in UV space, so the left edge stays pinned to
// the bar no matter which way the enemy is facing. The quad is kept
// turned toward the camera by Scripts/Enemies/enemy_health_bar.gd
// (this build's `billboard` render mode fails to compile), and
// billboard-style rotation in code keeps the bar upright.

// Red fill, matching the player's HUD health bar.
uniform vec4 fill_color : source_color = vec4(1.0, 0.0, 0.0, 1.0);
// Backing shown in the part of the bar that is already drained.
uniform vec4 back_color : source_color = vec4(0.0, 0.0, 0.0, 0.6);
// 0 = empty, 1 = full. Written by Scripts/Enemies/enemy_health_bar.gd.
uniform float fill_ratio : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	float filled = step(UV.x, fill_ratio);
	ALBEDO = mix(back_color.rgb, fill_color.rgb, filled);
	ALPHA = mix(back_color.a, fill_color.a, filled);
}
