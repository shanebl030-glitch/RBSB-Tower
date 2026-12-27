// Atlas frame per instance: INSTANCE_CUSTOM.x = frame index, .y = 1 for facing left (mirror). Created By Shane BlackbuRn
shader_type canvas_item;
uniform vec2 grid = vec2(9.0, 4.0);
varying vec4 cdata;
void vertex() { cdata = INSTANCE_CUSTOM; }
void fragment() {
	vec2 uv = UV;
	if (cdata.y > 0.5) { uv.x = 1.0 - uv.x; }
	float f = floor(cdata.x + 0.5);
	vec2 cell = vec2(mod(f, grid.x), floor(f / grid.x));
	COLOR = texture(TEXTURE, (cell + uv) / grid);
}
