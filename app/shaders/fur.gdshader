// Soft tabby fur for the stand-in cat. Colour comes from object space, so each
// primitive part (unit sphere or capsule) gets stripes and a cream underside
// without textures. Wrap lighting plus a faint rim keeps the storybook look.
shader_type spatial;
render_mode diffuse_lambert_wrap, specular_disabled;

uniform vec3 fur_color : source_color = vec3(0.87, 0.58, 0.31);
uniform vec3 stripe_color : source_color = vec3(0.76, 0.45, 0.20);
uniform vec3 cream_color : source_color = vec3(0.98, 0.91, 0.80);
uniform vec3 stripe_axis = vec3(0.0, 0.0, 1.0);
uniform float stripe_freq = 4.0;      // stripes per object-space unit
uniform float stripe_amount : hint_range(0.0, 1.0) = 0.75;
uniform vec3 cream_dir = vec3(0.0, -1.0, 0.0);
uniform float cream_start = 0.25;     // dot(normal, cream_dir) where cream begins
uniform vec3 cream_dir2 = vec3(0.0, 0.0, 1.0);
uniform float cream2_start = 2.0;     // > 1 disables the second cream patch
uniform float cream_soft = 0.22;
uniform float rim_strength = 0.16;

varying vec3 obj_pos;
varying vec3 obj_nrm;

void vertex() {
	obj_pos = VERTEX;
	obj_nrm = NORMAL;
}

void fragment() {
	vec3 n = normalize(obj_nrm);
	float wobble = sin(obj_pos.x * 9.0 + obj_pos.y * 5.0) * 0.18;
	float s = sin((dot(obj_pos, stripe_axis) * stripe_freq + wobble) * 6.2831853);
	float stripe = smoothstep(0.30, 0.75, s) * stripe_amount;
	vec3 col = mix(fur_color, stripe_color, stripe);
	float c1 = smoothstep(cream_start, cream_start + cream_soft, dot(n, normalize(cream_dir)));
	float c2 = smoothstep(cream2_start, cream2_start + cream_soft, dot(n, normalize(cream_dir2)));
	col = mix(col, cream_color, max(c1, c2));
	ALBEDO = col;
	ROUGHNESS = 1.0;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = col * rim * rim_strength;
}
