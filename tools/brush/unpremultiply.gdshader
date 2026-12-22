shader_type texture_blit;
render_mode blend_disabled;

uniform sampler2D stroke : hint_blit_source0, filter_nearest;
uniform sampler2D alpha_table : filter_nearest;
uniform ivec2 origin;

void blit() {
	vec4 pixel = texelFetch(stroke, origin + ivec2(FRAGCOORD.xy), 0);
	ivec4 bytes = ivec4(round(pixel * 255.0));
	COLOR0 = vec4(
		texelFetch(alpha_table, bytes.ra, 0).r,
		texelFetch(alpha_table, bytes.ga, 0).r,
		texelFetch(alpha_table, bytes.ba, 0).r,
		pixel.a
	);
}
