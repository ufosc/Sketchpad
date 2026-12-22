shader_type texture_blit;
render_mode blend_sub;

uniform sampler2D mask : hint_blit_source0, filter_nearest;

void blit() {
	// Subtract coverage from alpha only. RGBA8 clamps the result at zero.
	COLOR0 = vec4(0.0, 0.0, 0.0, texture(mask, UV).a);
}
