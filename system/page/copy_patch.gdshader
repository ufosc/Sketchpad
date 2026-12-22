shader_type texture_blit;
render_mode blend_disabled;

uniform sampler2D patch : hint_blit_source0, filter_nearest;

void blit() {
	COLOR0 = texture(patch, UV);
}
