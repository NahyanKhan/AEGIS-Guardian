shader_type spatial;
render_mode diffuse_lambert;

uniform float fog_amount : hint_range(0.0, 1.0) = 1.0;
uniform float pulse_amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 p = fract(UV * vec2(3.0, 2.0)) - 0.5;
	vec2 cell = floor(p * 58.0) / 58.0;
	float r = length(cell);
	float a = TIME * 0.55 + r * 6.0;
	vec2 q = mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a))) * cell;
	float cloud = 0.5 + 0.25 * sin(q.x * 19.0 + cos(q.y * 12.0)) + 0.25 * cos(q.y * 24.0 + TIME);
	float pixel = fract(sin(dot(cell,vec2(23.3,73.8))) * 1363.7);
	float haze = cloud * (0.72 + pixel * 0.28);
	float beat = 0.5 + 0.5 * sin(TIME * 3.8);
	float ring = 1.0 - smoothstep(0.006,0.018,abs(length(p) - 0.39 - beat * 0.042));
	float rim = smoothstep(0.47,0.49,max(abs(p.x),abs(p.y)));
	// v4: a dusty tarp while locked; copper pulse when it is the next door;
	// once unlocked the chip shows a bright Intel-blue rim (linear #0071C5).
	vec3 chip = vec3(0.035, 0.045, 0.05);
	vec3 tarp = vec3(0.30, 0.27, 0.22) * (0.82 + 0.18 * haze);
	ALBEDO = mix(chip, tarp, fog_amount);
	vec3 intel_blue = vec3(0.0, 0.165, 0.558);
	vec3 copper = vec3(0.77, 0.40, 0.10);
	EMISSION = mix(intel_blue * 2.6 * rim,
		copper * 1.7 * pulse_amount * (ring * (0.8 + beat) + rim), fog_amount);
	ROUGHNESS = 1.0;
}
