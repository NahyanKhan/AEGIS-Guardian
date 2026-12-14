shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

uniform int palette_id : hint_range(0, 5) = 0;
uniform float wireframe_mix : hint_range(0.0, 1.0) = 0.0;
uniform float pulse_intensity : hint_range(0.0, 2.0) = 0.0;
uniform float trace_scroll_speed : hint_range(-4.0, 4.0) = 0.0;
uniform float emission_strength : hint_range(0.0, 4.0) = 1.6;
uniform int pattern_mode : hint_range(0, 3) = 0;

// Linear RGB constants avoid per-pixel sRGB conversions.
void fragment() {
	vec3 base = vec3(0.0);
	vec3 trim = vec3(0.0);
	vec3 primary = vec3(0.0);
	vec3 accent = vec3(0.0);
	vec3 third = vec3(0.0);
	if (palette_id == 0) { // Hub
		base = vec3(0.002428, 0.004025, 0.009134); // #080D18
		trim = vec3(0.008023, 0.012286, 0.024158); // #161D2B
		primary = vec3(0.000000, 0.165132, 0.558340); // #0071C5
		accent = vec3(0.000000, 0.571125, 0.982251); // #00C7FD
	}
	else if (palette_id == 1) { // Core Complex
		base = vec3(0.008568, 0.026241, 0.063010); // #172D47
		trim = vec3(0.039546, 0.088656, 0.162029); // #385470
		primary = vec3(0.715694, 0.854993, 1.000000); // #DCEEFF
		accent = vec3(0.000000, 0.300544, 1.000000); // #0095FF
	}
	else if (palette_id == 2) { // Render Forge
		base = vec3(0.005182, 0.009134, 0.020289); // #101827
		trim = vec3(0.017642, 0.033105, 0.063010); // #243347
		primary = vec3(0.000000, 0.871367, 1.000000); // #00F0FF
		accent = vec3(1.000000, 0.027321, 0.291771); // #FF2E93
		third = vec3(1.000000, 0.423268, 0.000000); // #FFAE00
	}
	else if (palette_id == 3) { // Neural Vault
		base = vec3(0.006049, 0.002428, 0.012983); // #12081E
		trim = vec3(0.029557, 0.008023, 0.048172); // #30163E
		primary = vec3(0.337164, 0.076185, 0.723055); // #9D4EDD
		accent = vec3(1.000000, 0.023153, 0.152926); // #FF2A6D
	}
	else if (palette_id == 4) { // Final Showdown
		base = vec3(0.005182, 0.006995, 0.011612); // #10141C
		trim = vec3(0.029557, 0.040915, 0.066626); // #303949
		primary = vec3(0.000000, 0.300544, 1.000000); // #0095FF
		accent = vec3(0.913099, 0.552011, 0.000000); // #F5C400
	}
	else if (palette_id == 5) { // Thermal Meltdown
		base = vec3(0.010960, 0.006995, 0.006049); // #1B1412
		trim = vec3(0.026241, 0.018500, 0.016807); // #2D2523
		primary = vec3(1.000000, 0.102242, 0.013702); // #FF5A1F
		accent = vec3(1.000000, 0.473531, 0.000911); // #FFB703
	}
	if (palette_id != 2) { third = accent; }

	// BoxMesh packs its six faces into a 3 x 2 UV atlas. Restore face-local UVs
	// and take derivatives before wrapping to avoid seams at the boundaries.
	vec2 atlas = UV * vec2(3.0, 2.0);
	vec2 uv = fract(atlas);
	vec2 p = abs(uv - 0.5);
	float edge = 0.5 - max(p.x, p.y);
	float aa = clamp(max(fwidth(atlas.x), fwidth(atlas.y)) * 0.55, 0.001, 0.025);
	float metal = 1.0 - smoothstep(0.045 - aa, 0.045 + aa, edge);
	vec3 light = vec3(0.0);
	// Positive speeds travel toward the chevron tip (decreasing face Y).
	float travel = uv.y + TIME * trace_scroll_speed;

	if (pattern_mode == 0) {
		// Mirrored 45-degree tracks terminate in plated contact pads.
		float bus = p.x - 0.19 - clamp(p.y - 0.18, 0.0, 0.13);
		float pad = length(p - vec2(0.19, 0.105));
		float line = 1.0 - smoothstep(0.009 - aa, 0.009 + aa, abs(bus));
		float ring = 1.0 - smoothstep(0.009 - aa, 0.009 + aa, abs(pad - 0.032));
		float rim = 1.0 - smoothstep(0.007 - aa, 0.007 + aa, abs(edge - 0.064));
		float chip = max(p.x, p.y);
		metal = max(metal, 1.0 - step(0.118, chip));
		light = primary * max(line * step(0.135, p.y), rim * step(0.1, min(p.x,p.y)));
		light += accent * ring + third * (1.0 - smoothstep(0.009-aa, 0.009+aa, abs(chip-0.082)));
	} else if (pattern_mode == 1) {
		float rail = 1.0 - smoothstep(0.022-aa, 0.022+aa, abs(p.x-0.43));
		float arrow = abs(fract((travel + p.x * 0.62) * 3.0) - 0.5);
		float mark = (1.0 - smoothstep(0.103-aa*3.0, 0.103+aa*3.0, arrow)) * (1.0-step(0.31,p.x));
		light = primary * mark + accent * rail + third * step(0.87,fract(travel*6.0)) * step(0.47,p.x);
	} else if (pattern_mode == 2) {
		metal = max(metal, 0.65 * step(0.45, fract(uv.x * 14.0)));
		float strip = 1.0 - smoothstep(0.033-aa, 0.033+aa, abs(p.x-0.355));
		light = primary * strip * step(p.y, 0.43) + accent * step(0.46,p.y);
		light += third * step(p.x,0.12) * step(0.8,fract(uv.y*12.0));
	} else {
		light = mix(primary, accent, 1.0 - smoothstep(0.08,0.32,p.x));
	}
	float pulse = 1.0 + pulse_intensity * (0.5 + 0.5 * sin(TIME*6.0 - uv.y*6.28318));
	float distance_to_wire = min(edge, abs(uv.x - uv.y) * 0.707);
	float wire = 1.0 - smoothstep(0.009-aa, 0.009+aa, distance_to_wire);
	ALBEDO = mix(mix(base, trim, metal), vec3(0.085), wireframe_mix);
	ROUGHNESS = mix(0.84, 0.32, metal);
	METALLIC = mix(palette_id == 4 ? 0.65 : 0.1, 0.72, metal) * (1.0-wireframe_mix);
	EMISSION = mix(light * emission_strength * pulse, vec3(0.045 + 0.75 * wire), wireframe_mix);
}
