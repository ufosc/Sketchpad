shader_type texture_blit;
render_mode blend_disabled;

uniform sampler2D layer_image : hint_blit_source0, filter_nearest;
uniform ivec2 origin;

void blit() {
	COLOR0 = texelFetch(layer_image, origin + ivec2(FRAGCOORD.xy), 0);
}
