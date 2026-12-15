class_name VFX3D
extends RefCounted

## Tactile 3D heist & combat visual effects (Blaster beam, Dynamite explosion,
## Shield shatter, Vault Gate coin burst) using lightweight mobile-friendly meshes.


const RAY_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, shadows_disabled, cull_disabled, depth_draw_never;
uniform vec4 tint : source_color = vec4(1.0, 0.8, 0.3, 1.0);
uniform float strength = 1.0;
uniform float spin = 0.5;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float rays = 0.55 + 0.45 * sin(a * 12.0 + TIME * spin) * sin(a * 7.0 - TIME * spin * 0.6);
	float body = pow(clamp(1.0 - r, 0.0, 1.0), 1.5);
	ALBEDO = tint.rgb * rays * body * strength * 1.6;
}
"""

static var _ray_shader: Shader = null
static var _ray_discs: Dictionary = {}   # radius -> PlaneMesh


## Flat burst of light lying on the board. The camera looks down steeply, so light columns
## read as fans; a disc of rays reads as a glow from any side.
static func make_ray_disc(col: Color, radius: float, strength: float = 1.0) -> MeshInstance3D:
	if _ray_shader == null:
		_ray_shader = Shader.new()
		_ray_shader.code = RAY_SHADER
	var mi := MeshInstance3D.new()
	if not _ray_discs.has(radius):
		var pm := PlaneMesh.new()
		pm.size = Vector2.ONE * radius * 2.0
		_ray_discs[radius] = pm
	mi.mesh = _ray_discs[radius]
	var m := ShaderMaterial.new()
	m.shader = _ray_shader
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("strength", strength)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func spawn_blaster_beam(parent: Node3D, from_pos: Vector3, to_pos: Vector3) -> void:
	var p0 := from_pos + Vector3(0.0, 0.55, 0.0)
	var p1 := to_pos + Vector3(0.0, 0.55, 0.0)
	var dist := p0.distance_to(p1)
	if dist < 0.05:
		return

	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.06
	cyl.bottom_radius = 0.06
	cyl.height = dist
	beam.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.25, 0.22)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.28, 0.16)
	mat.emission_energy_multiplier = 3.5
	beam.material_override = mat
	parent.add_child(beam)

	beam.position = p0.lerp(p1, 0.5)
	beam.look_at(p1, Vector3.UP)
	beam.rotate_object_local(Vector3.RIGHT, PI * 0.5)

	var tw := beam.create_tween()
	tw.tween_property(beam, "scale", Vector3(2.2, 1.0, 2.2), 0.08)
	tw.tween_property(beam, "scale", Vector3(0.05, 1.0, 0.05), 0.14)
	tw.tween_callback(beam.queue_free)


static func spawn_explosion(parent: Node3D, pos: Vector3, accent: Color = Color(1.0, 0.42, 0.10)) -> void:
	var root := Node3D.new()
	root.position = pos + Vector3(0.0, 0.35, 0.0)
	parent.add_child(root)

	var flash := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.35
	sm.height = 0.70
	flash.mesh = sm
	var fmat := StandardMaterial3D.new()
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fmat.albedo_color = Color(accent.r, accent.g, accent.b, 0.85)
	fmat.emission_enabled = true
	fmat.emission = accent
	fmat.emission_energy_multiplier = 3.2
	flash.material_override = fmat
	root.add_child(flash)

	var tw := root.create_tween()
	tw.tween_property(flash, "scale", Vector3(2.8, 2.8, 2.8), 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(fmat, "albedo_color:a", 0.0, 0.26)
	tw.tween_callback(root.queue_free)


static func spawn_coin_burst(parent: Node3D, pos: Vector3) -> void:
	var coin_mesh := CylinderMesh.new()
	coin_mesh.top_radius = 0.10
	coin_mesh.bottom_radius = 0.10
	coin_mesh.height = 0.04
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.82, 0.16)
	mat.metallic = 0.8
	mat.roughness = 0.2
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.78, 0.12)
	mat.emission_energy_multiplier = 1.6

	for i in range(6):
		var c := MeshInstance3D.new()
		c.mesh = coin_mesh
		c.material_override = mat
		c.position = pos + Vector3(0.0, 0.5, 0.0)
		parent.add_child(c)
		var ang := (TAU * float(i)) / 6.0
		var peak := c.position + Vector3(cos(ang) * 0.55, 1.35 + (i % 2) * 0.3, sin(ang) * 0.55)
		var tw := c.create_tween()
		tw.tween_property(c, "position", peak, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(c, "rotation:y", TAU * 2.0, 0.35)
		tw.tween_property(c, "scale", Vector3(0.05, 0.05, 0.05), 0.14)
		tw.tween_callback(c.queue_free)


static func spawn_shield_shatter(parent: Node3D, pos: Vector3) -> void:
	spawn_explosion(parent, pos, Color(0.20, 0.88, 1.0))


static func spawn_floating_text(parent: Node3D, pos: Vector3, text: String, color: Color = Color("#FFE27A"), icon: Texture2D = null) -> void:
	## Rising "+40" style callout for pickups, banking and steals.
	var root := Node3D.new()
	root.position = pos + Vector3(0.0, 1.2, 0.0)
	parent.add_child(root)
	var lbl := Label3D.new()
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.pixel_size = 0.011
	lbl.font = UIStyle.get_display_font()
	lbl.font_size = 52
	lbl.outline_size = 14
	lbl.outline_modulate = Color("#1A1205")
	lbl.modulate = color
	lbl.text = text
	lbl.no_depth_test = true
	lbl.render_priority = 30
	lbl.outline_render_priority = 29
	root.add_child(lbl)
	if icon != null:
		var spr := Sprite3D.new()
		spr.texture = icon
		spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		spr.pixel_size = 0.002
		spr.offset = Vector2(-140.0 - text.length() * 80.0, 0.0)
		spr.no_depth_test = true
		spr.render_priority = 30
		root.add_child(spr)
	var tw := root.create_tween()
	tw.tween_property(root, "position:y", root.position.y + 1.1, 0.9).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(lbl, "modulate:a", 0.0, 0.9).set_delay(0.45)
	tw.parallel().tween_property(lbl, "outline_modulate:a", 0.0, 0.9).set_delay(0.45)
	tw.tween_callback(root.queue_free)
