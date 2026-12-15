// AEGIS v4 shared cel shader. Forward Mobile safe: no screen reads, no loops.
// Palettes live in ToonStyle.gd; this shader only knows colours and amounts.
shader_type spatial;
render_mode cull_back, diffuse_toon, specular_toon;

uniform vec4 albedo_color : source_color = vec4(0.85, 0.85, 0.85, 1.0);
uniform vec4 palette_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float shade_steps : hint_range(2.0, 4.0, 1.0) = 3.0;
uniform float shadow_strength : hint_range(0.0, 1.0) = 0.45;
uniform vec4 rim_color : source_color = vec4(1.0, 0.96, 0.9, 1.0);
uniform float rim_strength : hint_range(0.0, 1.5) = 0.25;
// 1 = greyscale (GPU Pixel Studio start), 0 = full colour.
uniform float desaturate : hint_range(0.0, 1.0) = 0.0;
// Dusty and dim before a level is won; 0 once its lights are back on.
uniform float dust_dim : hint_range(0.0, 0.6) = 0.0;
// Matte by default. Only accents go above the 1.15 glow threshold.
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy : hint_range(0.0, 5.0) = 0.0;

// Optional kit detail for TileKit surfaces. pattern_mode -1 is a plain prop.
// 0 PCB pads, 1 lane arrows, 2 heatsink fins, 3 trace strip.
uniform int pattern_mode : hint_range(-1, 3) = -1;
uniform vec4 detail_color : source_color = vec4(0.45, 0.45, 0.45, 1.0);
uniform vec4 line_color : source_color = vec4(0.95, 0.91, 0.81, 1.0);
uniform float trace_scroll_speed : hint_range(-4.0, 4.0) = 0.0;
// Grey wireframe look kept for the GPU district reveal.
uniform float wireframe_mix : hint_range(0.0, 1.0) = 0.0;
uniform float pulse_intensity : hint_range(0.0, 2.0) = 0.0;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);
const vec3 DUST = vec3(0.42, 0.38, 0.33);

void fragment() {
	vec3 base = albedo_color.rgb;
	float line = 0.0;
	float wire = 0.0;
	if (pattern_mode >= 0) {
		// BoxMesh packs its faces into a 3 x 2 UV atlas; restore face-local UVs.
		vec2 atlas = UV * vec2(3.0, 2.0);
		vec2 uv = fract(atlas);
		vec2 p = abs(uv - 0.5);
		float edge = 0.5 - max(p.x, p.y);
		float aa = clamp(max(fwidth(atlas.x), fwidth(atlas.y)) * 0.55, 0.001, 0.025);
		float metal = 1.0 - smoothstep(0.045 - aa, 0.045 + aa, edge);
		float travel = uv.y + TIME * trace_scroll_speed;
		if (pattern_mode == 0) {
			float bus = p.x - 0.19 - clamp(p.y - 0.18, 0.0, 0.13);
			float pad = length(p - vec2(0.19, 0.105));
			line = (1.0 - smoothstep(0.012 - aa, 0.012 + aa, abs(bus))) * step(0.135, p.y);
			line = max(line, 1.0 - smoothstep(0.011 - aa, 0.011 + aa, abs(pad - 0.032)));
			metal = max(metal, 1.0 - step(0.118, max(p.x, p.y)));
		} else if (pattern_mode == 1) {
			float arrow = abs(fract((travel + p.x * 0.62) * 3.0) - 0.5);
			line = (1.0 - smoothstep(0.103 - aa * 3.0, 0.103 + aa * 3.0, arrow)) * (1.0 - step(0.31, p.x));
			metal = max(metal, 1.0 - smoothstep(0.022 - aa, 0.022 + aa, abs(p.x - 0.43)));
		} else if (pattern_mode == 2) {
			metal = max(metal, step(0.45, fract(uv.x * 14.0)));
			line = (1.0 - smoothstep(0.033 - aa, 0.033 + aa, abs(p.x - 0.355))) * step(p.y, 0.43);
		} else {
			line = 1.0 - smoothstep(0.08, 0.32, p.x);
		}
		base = mix(base, detail_color.rgb, metal);
		base = mix(base, line_color.rgb, line);
		wire = 1.0 - smoothstep(0.009 - aa, 0.009 + aa, min(edge, abs(uv.x - uv.y) * 0.707));
	}
	vec3 col = base * palette_tint.rgb;
	// Kit lines emit only where they are drawn; plain props emit across the surface.
	float emit_mask = pattern_mode >= 0 ? line : 1.0;
	float pulse = 1.0 + pulse_intensity * (0.5 + 0.5 * sin(TIME * 6.0 - UV.y * 6.28318));
	vec3 glow = emission_color.rgb * emission_energy * emit_mask * pulse;

	col = mix(col, vec3(dot(col, LUMA)), desaturate);
	glow = mix(glow, vec3(dot(glow, LUMA)), desaturate);
	col = mix(col, DUST * dot(col, LUMA) * 1.6, dust_dim * 0.5) * (1.0 - 0.6 * dust_dim);
	glow *= 1.0 - dust_dim;

	ALBEDO = mix(col, vec3(0.085), wireframe_mix);
	EMISSION = mix(glow, vec3(0.045 + 0.75 * wire), wireframe_mix);
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
}

void light() {
	float n_dot_l = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float lit = n_dot_l * ATTENUATION;
	float bands = max(shade_steps - 1.0, 1.0);
	float band = floor(lit * bands + 0.5) / bands;
	// The sun keeps a flat shadow band; local lights fade to nothing past their range.
	float amount = LIGHT_IS_DIRECTIONAL ? mix(1.0 - shadow_strength, 1.0, band) : band;
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * amount;
	float rim = smoothstep(0.58, 0.64, 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0));
	SPECULAR_LIGHT += rim_color.rgb * rim * rim_strength * band * LIGHT_COLOR / PI;
}
