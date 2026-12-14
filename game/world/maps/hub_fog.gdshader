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
	ALBEDO = mix(vec3(0.006,0.063,0.042),vec3(0.007,0.014,0.033),fog_amount);
	EMISSION = mix(vec3(0.02,1.0,0.46) * (rim + 0.035),
		vec3(0.04,0.105,0.21) * haze + pulse_amount * vec3(0.0,0.64,1.0) *
		(ring * (0.8 + beat) + haze * 0.32 + rim), fog_amount);
	ROUGHNESS = 0.65;
}
