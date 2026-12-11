shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

// Friendly Fire & Brimstone — halftone toon shader.
// 2-3 band stepped diffuse (no smooth PBR falloff), Ben-Day dots ONLY
// in the mid-tone shadow band (NdotL 0.15-0.45), solid ink in deep
// shadows, flat punchy lit highlights, neon cyan/magenta rim light.
// Gem's spec: ink is never pure black — indigo-black #12101E for
// characters, warm sepia-ink #261C1A for architecture (set per material).

uniform vec4 albedo : source_color = vec4(0.494, 0.839, 0.722, 1.0);
uniform vec4 ink_color : source_color = vec4(0.149, 0.110, 0.102, 1.0);
uniform vec4 rim_cyan : source_color = vec4(0.0, 0.95, 1.0, 1.0);
uniform vec4 rim_magenta : source_color = vec4(1.0, 0.15, 0.75, 1.0);
uniform float rim_power = 4.0;
uniform float rim_strength = 0.55;
uniform vec2 dot_density = vec2(320.0, 180.0);
uniform float dot_size = 0.30;
uniform bool crosshatch = false;
uniform float band_mid_low = 0.15;
uniform float band_mid_high = 0.45;

varying vec2 screen_uv;
varying vec3 world_pos;

void vertex() {
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	screen_uv = clip.xy / clip.w * 0.5 + 0.5;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	ALBEDO = albedo.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

float halftone_dot(vec2 uv) {
	vec2 cell = fract(uv * dot_density);
	float d = distance(cell, vec2(0.5));
	return 1.0 - smoothstep(dot_size - 0.12, dot_size + 0.05, d);
}

void light() {
	float ndotl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	vec3 base = ALBEDO * LIGHT_COLOR;
	vec3 col;
	if (ndotl > band_mid_high) {
		// Lit highlights: flat and punchy, no falloff.
		col = base;
	} else if (ndotl > band_mid_low) {
		// Mid-tone shadow band: Ben-Day dots ONLY here.
		float dots = halftone_dot(screen_uv);
		col = mix(base * 0.55, ink_color.rgb, dots * 0.75);
		if (crosshatch) {
			float hatch = step(0.5, fract((screen_uv.x + screen_uv.y) * 140.0));
			col = mix(col, ink_color.rgb, hatch * 0.35);
		}
	} else {
		// Deep core shadows: solid ink (never pure black).
		col = ink_color.rgb * 0.9;
	}
	DIFFUSE_LIGHT = col * ATTENUATION;
	// Neon rim: cyan on one side, magenta on the other, by world position.
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	vec3 rim_col = mix(rim_cyan.rgb, rim_magenta.rgb, step(0.5, fract(world_pos.x * 0.13 + world_pos.z * 0.17)));
	SPECULAR_LIGHT += rim_col * rim * rim_strength;
}
