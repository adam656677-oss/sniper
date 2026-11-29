shader_type spatial;

// A screen-space flare for telegraphs: a counter-sniper's scope glint and a
// drone's beacon. The quad is drawn facing the camera at a fixed size in pixels
// whatever the distance or field of view, so it reads at 400 m from the hip
// and does not swamp a 12x scope. The node's scale multiplies the size; depth
// testing still hides it behind cover. Brightness and colour are per material;
// energy lifts the colour above 1 so tonemapping leaves it glaring white.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, blend_mix;

uniform vec4 color : source_color = vec4(1.0, 0.96, 0.82, 1.0);
uniform float pixel_size = 26.0;
uniform float intensity = 1.0;
uniform float energy = 3.0;
uniform float rays = 1.0; // 0 for a round dot, 1 for a star of lens streaks

void vertex() {
	vec4 centre = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0));
	float scale = length(MODEL_MATRIX[0].xyz);
	vec2 offset = VERTEX.xy * 2.0 * pixel_size * scale / VIEWPORT_SIZE;
	POSITION = centre + vec4(offset * centre.w, 0.0, 0.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float core = exp(-dot(p, p) * 14.0);
	float streaks = exp(-abs(p.y) * 30.0) * max(0.0, 1.0 - abs(p.x)) + exp(-abs(p.x) * 30.0) * max(0.0, 1.0 - abs(p.y)) * 0.6;
	ALBEDO = color.rgb * energy;
	ALPHA = clamp((core + streaks * rays * 0.8) * intensity, 0.0, 1.0) * color.a;
}
