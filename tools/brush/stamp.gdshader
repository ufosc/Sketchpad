shader_type texture_blit;
render_mode blend_mix;

uniform sampler2D stamp : hint_blit_source0, filter_nearest;
uniform vec2 offset;

void blit() {
	COLOR0 = texture(stamp, UV + offset) * MODULATE;
}
