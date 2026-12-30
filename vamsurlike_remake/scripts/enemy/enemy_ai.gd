class_name EnemyAI
extends CharacterBody2D

@export var enemy_data: EnemyData
var current_pattern: String = "chase"
var player_ref: Node2D
var _sprite: Node2D  # built body (Sprite) — rebuilt when the horizontal movement direction flips
var _body_facing := 1   # sticky facing the Body was built for (-1 left / +1 right)

@export var move_speed: float = 80.0

# Chase state
var chase_distance: float = 50.0

# Ranged state
var ranged_target_distance: float = 200.0
var last_shot_time: float = -999.0
var shot_interval: float = 2.0

# Charge state
enum ChargeState { IDLE, CHARGING, COOLDOWN }
var charge_state: int = ChargeState.IDLE
var charge_timer: float = 0.0
const CHARGE_DURATION: float = 0.5
const CHARGE_COOLDOWN: float = 2.0
const CHARGE_SPEED_MULTIPLIER: float = 3.0

# Combat state
var current_hp: int = 50
var is_alive: bool = true

# Contact attack state (damage dealt when the player touches this enemy)
var last_contact_hit_time: float = -999.0
const CONTACT_HIT_COOLDOWN: float = 0.8
# Distance at which contact damage triggers — sum of enemy (16px) and player (18px) radii.
const CONTACT_RADIUS: float = 34.0
var contact_radius: float = CONTACT_RADIUS

signal died

func _ready() -> void:
	# Add to enemies group so AutoAttack can find them
	add_to_group("enemies")

	# Collision setup: enemies live on layer 2 and detect only obstacles
	# (layer 4) so they cannot walk through trees/rocks. They never physically
	# collide with the player or each other — contact damage is distance-based
	# instead, so chasing enemies pass through the player without sticking to them.
	collision_layer = 2
	collision_mask = MapConfig.OBSTACLE_MASK

	# Auto-discover player reference
	player_ref = _find_player()

	# Initialize from enemy_data if set
	if enemy_data != null:
		current_hp = enemy_data.hp
		current_pattern = enemy_data.ai_pattern
		move_speed = enemy_data.speed

	# Per-pattern size / hitbox / contact range — the boss is a giant mechanical suit,
	# the knight carries shield and sword (bigger than a normal soldier), the mage slightly smaller.
	var size_scale := 1.0
	var hitbox_radius := 16.0
	match current_pattern:
		"knight":
			size_scale = 1.25
			hitbox_radius = 20.0
			contact_radius = 42.0
		"mage":
			size_scale = 1.05
			hitbox_radius = 17.0
			contact_radius = 36.0
		"boss":
			size_scale = 2.35
			hitbox_radius = 38.0
			contact_radius = 62.0

	# NOTE: projectile scene is loaded lazily in _fire_projectile() — a compile-
	# time preload here creates a circular dependency (projectile.tscn ->
	# projectile.gd -> EnemyAI class -> enemy_ai.gd -> projectile.tscn) that
	# intermittently breaks resource loading with "Parse Error: Busy".

	# Build the quarter-view black-armored soldier (shadow + boots + tunic + helmet + weapon) if
	# the scene doesn't provide one — flat boxes read as top-down; this reads as
	# viewed from above at an angle. The armor is always black; only the helmet
	# plume stays pattern-coded so enemy types remain distinguishable at a glance.
	if find_child("Sprite") == null:
		var body := Node2D.new()
		body.name = "Sprite"
		body.scale = Vector2(size_scale, size_scale)

		_build_into(body, 1)   # initial facing right (sticky default)
		add_child(body)
		_sprite = body

	# Add collision shape if the scene doesn't provide one
	if not _has_collision_shape():
		var collision := CollisionShape2D.new()
		var shape := CircleShape2D.new()
		shape.radius = hitbox_radius
		collision.shape = shape
		add_child(collision)


func _build_into(body: Node2D, facing := 1) -> void:
	if current_pattern == "boss":
		# Boss — blood-red giant mechanical suit holding a red lance (custom drawing path)
		_build_boss(body, facing)
	else:
		var base := Color(0.78, 0.24, 0.20)   # chase crimson (default) — plume only; cathedral CRIMSON
		match current_pattern:
			"ranged":
				base = Color(0.42, 0.52, 0.72)  # muted steel-blue for ranged (was purple — off-palette)
			"charge":
				base = Color(0.63, 0.09, 0.14)  # deep crimson for charge (v2 #a01624)
			"knight":
				base = Color(0.71, 0.78, 0.86)  # pale steel for the shieldbearer (v2 #b6c6dc)
			"mage":
				base = Color(0.42, 0.44, 0.82)  # arcane indigo for the hexweaver (was violet — harmonized to v2 blue family)

		# Ground shadow — light from upper-left, so the shadow falls lower-right and peeks out below the base
		var shadow := Polygon2D.new()
		shadow.polygon = _ellipse_polygon(15.0, 6.0)
		shadow.color = Color(0, 0, 0, 0.30)
		shadow.position = Vector2(4, 9)
		body.add_child(shadow)

		if current_pattern == "mage":
			# Hexweaver — hooded robed figure instead of the black soldier (indigo, harmonized from violet to the v2 blue family)
			var robe := Polygon2D.new()
			robe.polygon = PackedVector2Array([
				Vector2(-11.0, 8.0), Vector2(11.0, 8.0), Vector2(7.5, -6.0),
				Vector2(-7.5, -6.0),
			])
			robe.color = Color(0.16, 0.15, 0.38, 1)   # deep indigo robe
			body.add_child(robe)
			var chest := Polygon2D.new()
			chest.polygon = _ellipse_polygon(9.0, 7.5)
			chest.color = Color(0.21, 0.20, 0.44, 1)   # indigo chest
			chest.position = Vector2(0, -3)
			body.add_child(chest)
			var hi := Polygon2D.new()
			hi.polygon = _ellipse_polygon(4.5, 3.5)
			hi.color = Color(0.32, 0.33, 0.58, 1)   # muted indigo-steel sheen
			hi.position = Vector2(-3.0, -6.5)
			body.add_child(hi)
			var hood := Polygon2D.new()
			hood.polygon = _ellipse_polygon(6.0, 6.5)
			hood.color = Color(0.13, 0.13, 0.32, 1)   # deep indigo hood
			hood.position = Vector2(facing * 2.5, -13.5)
			body.add_child(hood)
			var face := Polygon2D.new()
			face.polygon = _ellipse_polygon(3.0, 2.6)
			face.color = Color(0.05, 0.05, 0.11, 1)   # near-black blue face shadow under the hood
			face.position = Vector2(facing * 2.0, -13.0)
			body.add_child(face)
			var eye := Polygon2D.new()
			eye.polygon = PackedVector2Array([Vector2(-1.6 + facing * 2.0, -13.4), Vector2(1.6 + facing * 2.0, -13.4), Vector2(0.8 + facing * 2.0, -12.3), Vector2(-0.8 + facing * 2.0, -12.3)])
			eye.color = Color(0.45, 0.60, 0.95, 1)   # glowing arcane-blue eye slit (was violet)
			body.add_child(eye)
		else:
			# Boots — two small near-black feet peeking below the tunic
			for side in [-1, 1]:
				var leg := Polygon2D.new()
				leg.polygon = _ellipse_polygon(3.5, 4.5)
				leg.color = Color(0.06, 0.06, 0.11)   # blue-black boots (cathedral near-black)
				leg.position = Vector2(side * 5.0, 6.0)
				body.add_child(leg)

			# Tunic — slightly flattened ellipse reads as viewed from above at an angle; dark blue-slate armor
			var circle := Polygon2D.new()
			circle.polygon = _ellipse_polygon(13.0, 10.5)
			if current_pattern == "knight":
				circle.color = Color(0.38, 0.42, 0.50, 1)   # steel-gray armored body (shieldbearer) — BORDER_STEEL
			else:
				circle.color = Color(0.15, 0.18, 0.24, 1)   # dark blue-slate armor body (v2 #262d3e)
			circle.position = Vector2(0, -3)
			body.add_child(circle)

			# Highlight — upper-left light source (subtle steel sheen on the dark armor)
			var hi := Polygon2D.new()
			hi.polygon = _ellipse_polygon(6.0, 4.5)
			if current_pattern == "knight":
				hi.color = Color(0.71, 0.78, 0.86, 1)   # bright steel sheen on the shieldbearer (v2 #b6c6dc)
			else:
				hi.color = Color(0.27, 0.31, 0.40, 1)   # blue-slate steel sheen (v2 #444e66)
			hi.position = Vector2(-4.0, -7.0)
			body.add_child(hi)

			# Helmet — dark iron circle with a gold circlet band and a pattern-colored plume on top
			var helmet := Polygon2D.new()
			helmet.polygon = _ellipse_polygon(6.5, 6.0)
			if current_pattern == "knight":
				helmet.color = Color(0.42, 0.46, 0.54, 1)   # steel helmet for the shieldbearer
			else:
				helmet.color = Color(0.19, 0.22, 0.29, 1)   # dark blue-slate iron helmet
			helmet.position = Vector2(facing * 2.5, -13.5)
			body.add_child(helmet)
			# Gold circlet at the helmet base — the cathedral/v2 signature warm-gold accent
			var circlet := Polygon2D.new()
			circlet.polygon = _ellipse_polygon(5.8, 1.4)
			circlet.color = Color(0.85, 0.68, 0.32, 1)   # ui_theme GOLD
			circlet.position = Vector2(facing * 2.5, -8.6)
			body.add_child(circlet)
			var helmet_hi := Polygon2D.new()
			helmet_hi.polygon = _ellipse_polygon(3.0, 2.4)
			helmet_hi.color = Color(0.49, 0.55, 0.68, 1)   # steel rim highlight (v2 #7c92b2)
			helmet_hi.position = Vector2(-1.8 + facing * 2.0, -15.5)
			body.add_child(helmet_hi)
			var plume := Polygon2D.new()
			plume.polygon = PackedVector2Array([Vector2(-1.8 + facing * 2.5, -18.5), Vector2(3.4 + facing * 2.5, -18.5), Vector2(0.6 + facing * 2.5, -24.5)])
			plume.color = base
			body.add_child(plume)

	# Weapon rides on the leading side (mirrors with movement direction) — spear for chase/charge, bow for ranged, staff for mage, shield+sword for knight, red lance for boss
	if current_pattern == "ranged":
		_build_bow(body, facing)
	elif current_pattern == "mage":
		_build_staff(body, facing)
	elif current_pattern == "knight":
		_build_shield_sword(body, facing)
	elif current_pattern == "boss":
		pass  # lance drawn inside _build_boss()
	else:
		_build_spear(body, facing)



func _rebuild_facing(facing: int) -> void:
	if _sprite == null or not is_instance_valid(_sprite):
		return
	for child in _sprite.get_children():
		_sprite.remove_child(child)
		child.free()
	_build_into(_sprite, facing)

func _has_collision_shape() -> bool:
	for child in get_children():
		if child is CollisionShape2D:
			return true
	return false

## AI runs in _physics_process (NOT _process): move_and_slide() must be called
## on the physics tick, otherwise enemy speed is tied to the render frame rate
## and stutters whenever the device's FPS drops under load.
func _physics_process(delta: float) -> void:
	if UltimateSkill.active:
		# 초필살기 이펙트 도중 — 이미 스폰된 적도 정지 (frozen while the ultimate plays).
		return
	if not is_alive or player_ref == null:
		return

	match current_pattern:
		"chase", "knight", "boss":
			_ai_chase(delta)
		"ranged", "mage":
			_ai_ranged(delta)
		"charge":
			_ai_charge(delta)

	# Keep enemies inside the map — charge state can push past the edge.
	var margin := 16.0
	global_position = global_position.clamp(Vector2(margin, margin), MapConfig.MAP_SIZE - Vector2(margin, margin))

	# Directional appearance: the Body is drawn separately for left-moving vs right-moving
	# travel (head features shift toward the movement side, weapon rides on the leading edge).
	# Rebuild only when the horizontal direction flips — not every frame. Threshold avoids flapping
	# on near-vertical movement; sticky facing is kept otherwise.
	if _sprite != null and is_instance_valid(_sprite):
		var speed := velocity.length()
		if speed > 1.0:
			var nx := velocity.x / speed
			if absf(nx) > 0.35 and int(sign(nx)) != _body_facing:
				_body_facing = int(sign(nx))
				_rebuild_facing(_body_facing)

	# Contact damage is distance-based (enemies no longer physically collide
	# with the player — mask 0) so chasing enemies pass through without sticking.
	_check_contact_damage()

func _ai_chase(delta: float) -> void:
	var direction := (player_ref.global_position - global_position).normalized()
	velocity = direction * move_speed
	move_and_slide()

func _ai_ranged(delta: float) -> void:
	var distance_to_player := global_position.distance_to(player_ref.global_position)
	var direction := (player_ref.global_position - global_position).normalized()

	if distance_to_player > ranged_target_distance:
		# Move toward player to get in range
		velocity = direction * move_speed
	elif distance_to_player < ranged_target_distance - 50.0:
		# Move away to maintain distance
		velocity = -direction * move_speed
	else:
		# Maintain position, stop moving
		velocity = Vector2.ZERO

	move_and_slide()

	# Fire projectiles at intervals using PoolManager
	var current_time := Time.get_ticks_msec() / 1000.0
	if current_time - last_shot_time >= shot_interval:
		last_shot_time = current_time
		_fire_projectile(direction)

func _ai_charge(delta: float) -> void:
	match charge_state:
		ChargeState.IDLE:
			velocity = Vector2.ZERO
			charge_timer += delta
			if charge_timer >= 1.0:
				charge_timer = 0.0
				charge_state = ChargeState.CHARGING

		ChargeState.CHARGING:
			var direction := (player_ref.global_position - global_position).normalized()
			velocity = direction * move_speed * CHARGE_SPEED_MULTIPLIER
			move_and_slide()
			charge_timer += delta
			if charge_timer >= CHARGE_DURATION:
				charge_timer = 0.0
				charge_state = ChargeState.COOLDOWN

		ChargeState.COOLDOWN:
			velocity = Vector2.ZERO
			charge_timer += delta
			if charge_timer >= CHARGE_COOLDOWN:
				charge_timer = 0.0
				charge_state = ChargeState.IDLE

func _build_spear(body: Node2D, facing := 1) -> void:
	# Long shaft with a steel tip, held up-right at rest (chase / charge soldiers).
	# Mirrored to the leading side when moving left — rotation flips the tip direction.
	var weapon := Node2D.new()
	weapon.position = Vector2(facing * 9, -6)
	weapon.rotation = (-0.62 if facing == 1 else PI + 0.62)
	body.add_child(weapon)

	var shaft := Polygon2D.new()
	shaft.polygon = PackedVector2Array([
		Vector2(0, -1.4), Vector2(26, -1.4), Vector2(26, 1.4), Vector2(0, 1.4),
	])
	shaft.color = Color(0.34, 0.22, 0.13)   # dark wood shaft
	weapon.add_child(shaft)

	var tip := Polygon2D.new()
	tip.polygon = PackedVector2Array([Vector2(25, -3.4), Vector2(34, 0), Vector2(25, 3.4)])
	tip.color = Color(0.85, 0.88, 0.93)       # bright steel tip
	weapon.add_child(tip)


func _build_bow(body: Node2D, facing := 1) -> void:
	# Bow arc bulging forward (+X) with a string between the tips — ranged soldiers.
	# The arc is symmetric about its horizontal axis, so rotating PI when moving left mirrors it cleanly.
	var weapon := Node2D.new()
	weapon.position = Vector2(facing * 10, -6)
	if facing == -1:
		weapon.rotation = PI
	body.add_child(weapon)

	var bow_pts := PackedVector2Array()
	for i in range(9):
		var a := lerpf(-1.15, 1.15, float(i) / 8.0)
		bow_pts.append(Vector2(cos(a) * 13.0 - 5.0, sin(a) * 13.0))
	var bow := Line2D.new()
	bow.points = bow_pts
	bow.width = 3.0
	bow.default_color = Color(0.34, 0.22, 0.13)   # dark wood bow
	weapon.add_child(bow)

	var string := Line2D.new()
	string.points = PackedVector2Array([bow_pts[0], bow_pts[8]])
	string.width = 1.5
	string.default_color = Color(0.85, 0.82, 0.75)   # light string
	weapon.add_child(string)


func _fire_projectile(direction: Vector2) -> void:
	# Lazy load: avoids a compile-time dependency cycle with projectile.tscn
	var scene := load("res://scenes/game/projectile.tscn") as PackedScene
	if scene == null:
		return

	var sm := get_node_or_null("/root/SoundManager")
	if sm != null:
		sm.play_shoot()

	# Magician enemies lay a ground field instead of firing ~10% of the time —
	# fire/ice/lightning dropped at the player's position; standing inside deals DoT damage.
	var is_mage := current_pattern == "mage"
	if is_mage and randf() < 0.10:
		_spawn_ground_field(direction)
		return

	# Magician enemies fire random elements instead of arrows; other patterns keep the arrow shape.
	var element := ""
	if is_mage:
		element = ["fire", "ice", "lightning"][randi() % 3]

	# Try to use PoolManager for projectile pooling
	var pool_manager := get_tree().get_first_node_in_group("pool_manager")
	if pool_manager != null and pool_manager.has_method("acquire"):
		var projectile: Projectile = pool_manager.acquire("projectile") as Projectile
		if projectile != null:
			projectile.global_position = global_position
			projectile.source_type = "enemy"
			if element != "":
				projectile.set_element(element)   # re-applies the visual with the magical shape
			else:
				# Pooled instances keep a stale element from a previous owner — clear it so archers always fire arrows.
				projectile.set_element("")
			projectile.set_velocity(direction * 300.0)
			if enemy_data != null:
				projectile.set_damage(enemy_data.attack)
	else:
		# Fallback: instantiate directly
		var projectile := scene.instantiate() as Projectile
		if projectile != null:
			var container := get_tree().current_scene
			if container == null:
				container = get_parent() if get_parent() != null else get_tree().root
			container.add_child(projectile)
			projectile.global_position = global_position
			projectile.source_type = "enemy"
			if element != "":
				projectile.set_element(element)   # re-applies the visual with the magical shape
			else:
				# Pooled instances keep a stale element from a previous owner — clear it so archers always fire arrows.
				projectile.set_element("")
			projectile.set_velocity(direction * 300.0)
			if enemy_data != null:
				projectile.set_damage(enemy_data.attack)


## Lays a fire/ice/lightning ground field at the player's position instead of firing —
## called by magician enemies ~10% of the time. Standing inside deals DoT damage per tick.
## Visually, one large field is faked with a cluster of small fields (same shape) that overlap
## into a single area; only the center sub-field owns DoT so overlapping edges never double-hit.
func _spawn_ground_field(direction: Vector2) -> void:
	if player_ref == null or not is_instance_valid(player_ref):
		return
	var element: String = ["fire", "ice", "lightning"][randi() % 3]
	# DoT ticks at ~30% of the enemy's attack per tick — full-attack ticks made fields far too deadly.
	var base_dmg: int = 10
	if enemy_data != null:
		base_dmg = enemy_data.attack
	var tick_dmg: int = int(base_dmg * 0.3)
	if tick_dmg < 1:
		tick_dmg = 1

	const OVERALL_RADIUS := 95.0   # effective hit area of the whole cluster (px)
	var center_pos := player_ref.global_position
	var offsets := [Vector2(0, 0)]
	for i in range(6):
		var a := TAU * (float(i) / 6.0) + randf() * 0.5
		var dist := 52.0 + randf() * 10.0
		offsets.append(Vector2(cos(a), sin(a)) * dist)

	for i in range(offsets.size()):
		var field := GroundField.new()
		field.name = "GroundField" if i == 0 else "GroundField_%d" % i
		var is_owner := (i == 0)
		# Center sub-field owns DoT with the overall cluster radius; edge fields are visual-only.
		var field_damage: int = tick_dmg if is_owner else 0
		field.setup(element, 38.0 + randf() * 6.0, 3.5, field_damage)
		if is_owner:
			field.damage_radius = OVERALL_RADIUS
		var container := get_tree().current_scene
		if container == null:
			container = get_parent() if get_parent() != null else get_tree().root
		container.add_child(field)
		field.global_position = center_pos + offsets[i]

func take_damage(amount: int) -> void:
	if not is_alive:
		return

	var sm := get_node_or_null("/root/SoundManager")
	if sm != null:
		sm.play_hit()
	var defense_value: int = 0
	if enemy_data != null:
		defense_value = enemy_data.defense
	var actual_damage: int = max(1, amount - defense_value)
	current_hp -= actual_damage

	if current_hp <= 0:
		current_hp = 0
		is_alive = false
		_on_defeated()


func _on_defeated() -> void:
	# Grant XP to the player for this kill (amount varies by enemy type/strength)
	# BEFORE emitting died: a level-up may pause the tree and show the skill
	# overlay, so it must not race with wave-clear handling inside `died`.
	var stats := _find_player_stats()
	if stats != null and stats.has_method("gain_xp"):
		var xp_value := 10
		if enemy_data != null:
			xp_value = enemy_data.xp_value
		stats.gain_xp(xp_value)
	died.emit()
	queue_free()


func _find_player_stats() -> Node:
	var player := _find_player()
	if player == null or not is_instance_valid(player):
		return null
	if player.has_method("get_node_or_null") and player.has_node("PlayerStats"):
		return player.get_node_or_null("PlayerStats")
	return null


func _check_contact_damage() -> void:
	if not is_alive or player_ref == null:
		return
	var distance := global_position.distance_to(player_ref.global_position)
	if distance > contact_radius:
		return
	# Cooldown so one enemy can't re-trigger every frame while in contact.
	var now := Time.get_ticks_msec() / 1000.0
	if now - last_contact_hit_time < CONTACT_HIT_COOLDOWN:
		return
	last_contact_hit_time = now

	var stats := player_ref.get_node_or_null("PlayerStats")
	if stats == null or not stats.has_method("take_damage"):
		return

	var damage: int = 5
	if enemy_data != null:
		damage = enemy_data.attack
	stats.take_damage(damage)


func _build_staff(body: Node2D, facing := 1) -> void:
	# Hexweaver staff — a dark rod with a glowing arcane-blue orb on top (ranged mage).
	var weapon := Node2D.new()
	weapon.position = Vector2(facing * 11, -6)
	body.add_child(weapon)

	var shaft := Line2D.new()
	shaft.points = PackedVector2Array([Vector2(0, 10), Vector2(0, -14)])
	shaft.width = 3.5
	shaft.default_color = Color(0.16, 0.15, 0.38)   # deep indigo rod (harmonized from violet)
	weapon.add_child(shaft)

	var orb := Polygon2D.new()
	orb.polygon = _ellipse_polygon(4.5, 4.5)
	orb.color = Color(0.45, 0.60, 0.95, 1)   # glowing arcane-blue orb (was violet)
	orb.position = Vector2(0, -16)
	weapon.add_child(orb)
	var glow := Polygon2D.new()
	glow.polygon = _ellipse_polygon(7.5, 7.5)
	glow.color = Color(0.30, 0.40, 0.85, 0.35)   # soft blue glow halo (was violet)
	glow.position = Vector2(0, -16)
	weapon.add_child(glow)
	# Orb drawn last so it sits on top of its own halo
	weapon.move_child(orb, weapon.get_child_count() - 1)


func _build_shield_sword(body: Node2D, facing := 1) -> void:
	# Shieldbearer — round steel shield on the left arm + a short blade on the right (melee tank).
	# Both parts ride on their respective sides; mirrored when moving left so the blade leads.
	var weapon := Node2D.new()
	weapon.position = Vector2(facing * 11, -6)
	body.add_child(weapon)
	# Sword — steel blade with dark guard and pommel, angled slightly forward
	var blade := Polygon2D.new()
	blade.polygon = PackedVector2Array([Vector2(-1.8, -12), Vector2(1.8, -12), Vector2(0.9, 4), Vector2(-0.9, 4)])
	blade.color = Color(0.80, 0.85, 0.92, 1)   # bright steel blade
	weapon.add_child(blade)
	var guard := Polygon2D.new()
	guard.polygon = PackedVector2Array([Vector2(-4.5, 3.5), Vector2(4.5, 3.5), Vector2(3.0, 6.5), Vector2(-3.0, 6.5)])
	guard.color = Color(0.32, 0.25, 0.17, 1)   # dark wood guard
	weapon.add_child(guard)
	var grip := Line2D.new()
	grip.points = PackedVector2Array([Vector2(0, 6.5), Vector2(0, 11)])
	grip.width = 3.5
	grip.default_color = Color(0.22, 0.16, 0.12)   # dark grip
	weapon.add_child(grip)

	var shield := Node2D.new()
	shield.position = Vector2(-facing * 13, -4)
	body.add_child(shield)
	var rim := Polygon2D.new()
	rim.polygon = _ellipse_polygon(8.5, 9.0)
	rim.color = Color(0.26, 0.30, 0.38, 1)   # blue-slate steel rim
	shield.add_child(rim)
	var face := Polygon2D.new()
	face.polygon = _ellipse_polygon(6.5, 7.0)
	face.color = Color(0.49, 0.55, 0.68, 1)   # steel shield face (v2 #7c92b2)
	shield.add_child(face)
	var boss := Polygon2D.new()
	boss.polygon = _ellipse_polygon(2.6, 2.8)
	boss.color = Color(0.85, 0.68, 0.32, 1)   # gold center stud — cathedral/v2 signature accent
	shield.add_child(boss)


func _build_boss(body: Node2D, facing := 1) -> void:
	# Blood-red armored mechanical knight — humanoid proportions (great helm, broad chest plate,
	# pauldrons, arms with vambraces, two armored legs) instead of the old round blob suit.
	# Mechanical flavor kept via rivets, vent slits and a glowing red core; everything else is angular.
	var shadow := Polygon2D.new()
	shadow.polygon = _ellipse_polygon(19.0, 7.5)
	shadow.color = Color(0, 0, 0, 0.34)
	shadow.position = Vector2(4, 13)
	body.add_child(shadow)

	# Cape — dark blood-red flowing behind the suit (angular folds)
	var cape := Polygon2D.new()
	cape.polygon = PackedVector2Array([
		Vector2(-11.0, -12.0), Vector2(11.0, -12.0),
		Vector2(16.5, 6.0), Vector2(13.0, 21.0), Vector2(7.0, 17.0),
		Vector2(2.0, 22.5), Vector2(-3.0, 18.0), Vector2(-9.0, 22.0), Vector2(-14.0, 16.0),
		Vector2(-17.0, 6.0),
	])
	cape.color = Color(0.42, 0.06, 0.08, 1)   # dark blood-red cape
	body.add_child(cape)
	var cape_shade := Polygon2D.new()
	cape_shade.polygon = PackedVector2Array([
		Vector2(-8.5, -11.0), Vector2(8.5, -11.0),
		Vector2(12.5, 6.0), Vector2(10.0, 17.5), Vector2(4.5, 14.0),
		Vector2(-1.0, 18.5), Vector2(-7.0, 15.5), Vector2(-11.5, 6.0),
	])
	cape_shade.color = Color(0.28, 0.04, 0.05, 1)   # darker inner fold of the cape
	body.add_child(cape_shade)

	# Legs — two angular armored legs with steel knee caps (below the hip plate)
	for side in [-1, 1]:
		var leg := Polygon2D.new()
		leg.polygon = PackedVector2Array([
			Vector2(side * 6.5 - 4.0, 9.0), Vector2(side * 6.5 + 4.0, 9.0),
			Vector2(side * 6.5 + 3.4, 20.0), Vector2(side * 6.5 - 3.4, 20.0),
		])
		leg.color = Color(0.14, 0.05, 0.06, 1)   # near-black armored greave
		body.add_child(leg)
		var knee := Polygon2D.new()
		knee.polygon = _ellipse_polygon(2.6, 2.0)
		knee.color = Color(0.55, 0.58, 0.65, 1)   # steel knee cap
		knee.position = Vector2(side * 6.5, 12.5)
		body.add_child(knee)
		var boot := Polygon2D.new()
		boot.polygon = PackedVector2Array([
			Vector2(side * 6.5 - 4.4, 19.0), Vector2(side * 6.5 + 4.4, 19.0),
			Vector2(side * 6.5 + 5.6, 22.5), Vector2(side * 6.5 - 3.2, 22.5),
		])
		boot.color = Color(0.09, 0.03, 0.04, 1)   # near-black armored boot toe
		body.add_child(boot)

	# Hips — flared angular plate below the narrow waist
	var hips := Polygon2D.new()
	hips.polygon = PackedVector2Array([
		Vector2(-11.0, 4.5), Vector2(11.0, 4.5), Vector2(13.5, 10.5), Vector2(-13.5, 10.5),
	])
	hips.color = Color(0.40, 0.06, 0.07, 1)   # darker red hip plate
	body.add_child(hips)
	var hips_hi := Polygon2D.new()
	hips_hi.polygon = PackedVector2Array([
		Vector2(-10.0, 5.5), Vector2(1.0, 5.5), Vector2(-2.0, 8.0), Vector2(-9.5, 8.0),
	])
	hips_hi.color = Color(0.55, 0.12, 0.13, 1)   # red sheen on the hip rim (upper-left light)
	body.add_child(hips_hi)

	# Waist — narrow mechanical band with vent slits and brass rivets
	var waist := Polygon2D.new()
	waist.polygon = PackedVector2Array([
		Vector2(-8.0, -1.0), Vector2(8.0, -1.0), Vector2(7.0, 5.5), Vector2(-7.0, 5.5),
	])
	waist.color = Color(0.30, 0.05, 0.06, 1)   # dark red narrow waist band
	body.add_child(waist)
	for i in range(3):
		var slit := Polygon2D.new()
		slit.polygon = PackedVector2Array([
			Vector2(-5.5, 0.6 + float(i) * 1.9), Vector2(5.5, 0.6 + float(i) * 1.9),
			Vector2(5.5, 1.4 + float(i) * 1.9), Vector2(-5.5, 1.4 + float(i) * 1.9),
		])
		slit.color = Color(0.12, 0.03, 0.04, 1)   # dark vent slits
		body.add_child(slit)
	for i in range(5):
		var rx := lerpf(-6.0, 6.0, float(i) / 4.0)
		var rivet := Polygon2D.new()
		rivet.polygon = _ellipse_polygon(1.25, 1.25)
		rivet.color = Color(0.85, 0.68, 0.32, 1)   # gold rivets along the band rim (cathedral accent)
		rivet.position = Vector2(rx, -0.6)
		body.add_child(rivet)

	# Torso — broad angular chest plate (wider at the top, tapering toward the waist)
	var chest := Polygon2D.new()
	chest.polygon = PackedVector2Array([
		Vector2(-15.5, -13.0), Vector2(15.5, -13.0), Vector2(11.5, 1.5), Vector2(-11.5, 1.5),
	])
	chest.color = Color(0.46, 0.07, 0.09, 1)   # blood-red armored chest plate
	body.add_child(chest)
	var hi := Polygon2D.new()
	hi.polygon = PackedVector2Array([
		Vector2(-14.0, -12.5), Vector2(1.5, -12.5), Vector2(-3.0, -7.0), Vector2(-11.5, -7.0),
	])
	hi.color = Color(0.62, 0.14, 0.15, 1)   # brighter red sheen on the upper-left plate
	body.add_child(hi)
	var chest_rim := Polygon2D.new()
	chest_rim.polygon = PackedVector2Array([
		Vector2(-11.5, -0.6), Vector2(11.5, -0.6), Vector2(10.8, 1.4), Vector2(-10.8, 1.4),
	])
	chest_rim.color = Color(0.24, 0.25, 0.30, 1)   # dark steel rim at the bottom edge of the plate
	body.add_child(chest_rim)

	# Shoulders — two large angular pauldrons on either side of the neck
	for side in [-1, 1]:
		var shoulder := Polygon2D.new()
		shoulder.polygon = PackedVector2Array([
			Vector2(side * 9.5, -13.5), Vector2(side * 19.0, -12.0),
			Vector2(side * 18.0, -6.0), Vector2(side * 9.0, -7.0),
		])
		shoulder.color = Color(0.30, 0.06, 0.07, 1)   # dark red pauldron
		body.add_child(shoulder)
		var shoulder_hi := Polygon2D.new()
		shoulder_hi.polygon = PackedVector2Array([
			Vector2(side * 10.5, -13.0), Vector2(side * 17.5, -11.8),
			Vector2(side * 16.5, -9.6), Vector2(side * 10.5, -10.4),
		])
		shoulder_hi.color = Color(0.55, 0.16, 0.17, 1)   # red sheen on the pauldron rim
		body.add_child(shoulder_hi)

	# Head — angular great helm with a T-shaped glowing slit and a thin blood-red crest fin
	var head := Polygon2D.new()
	head.polygon = PackedVector2Array([
		Vector2(-6.5 + facing * 1.5, -13.5), Vector2(6.5 + facing * 1.5, -13.5),
		Vector2(4.8 + facing * 1.5, -20.5), Vector2(-4.8 + facing * 1.5, -20.5),
	])
	head.color = Color(0.22, 0.05, 0.06, 1)   # dark mechanical helmet shell
	body.add_child(head)
	var head_hi := Polygon2D.new()
	head_hi.polygon = PackedVector2Array([
		Vector2(-6.0 + facing * 1.5, -13.8), Vector2(-1.0 + facing * 1.5, -13.8),
		Vector2(-2.4 + facing * 1.5, -19.8), Vector2(-4.6 + facing * 1.5, -19.8),
	])
	head_hi.color = Color(0.36, 0.10, 0.11, 1)   # red sheen on the upper-left shell edge
	body.add_child(head_hi)
	var slit := Polygon2D.new()
	slit.polygon = PackedVector2Array([
		Vector2(-4.6 + facing * 1.5, -17.9), Vector2(4.6 + facing * 1.5, -17.9),
		Vector2(3.8 + facing * 1.5, -16.7), Vector2(-3.8 + facing * 1.5, -16.7),
	])
	slit.color = Color(1.00, 0.22, 0.14, 1)   # glowing red T-visor slit (horizontal bar)
	body.add_child(slit)
	var slit_v := Polygon2D.new()
	slit_v.polygon = PackedVector2Array([
		Vector2(-1.3 + facing * 1.5, -17.9), Vector2(1.3 + facing * 1.5, -17.9),
		Vector2(0.8 + facing * 1.5, -15.6), Vector2(-0.8 + facing * 1.5, -15.6),
	])
	slit_v.color = Color(1.00, 0.22, 0.14, 1)   # T-visor vertical stem
	body.add_child(slit_v)
	var crest := Polygon2D.new()
	crest.polygon = PackedVector2Array([
		Vector2(-1.6 + facing * 1.5, -20.3), Vector2(1.6 + facing * 1.5, -20.3),
		Vector2(0.9 + facing * 1.5, -25.5), Vector2(-0.9 + facing * 1.5, -25.5),
	])
	crest.color = Color(0.62, 0.10, 0.12, 1)   # blood-red crest fin on the great helm
	body.add_child(crest)

	# Chest core — glowing red vent (the suit's power heart) with a soft halo
	var core_glow := Polygon2D.new()
	core_glow.polygon = _ellipse_polygon(6.0, 7.0)
	core_glow.color = Color(1.00, 0.22, 0.14, 0.30)   # soft red halo around the core
	core_glow.position = Vector2(0, -6.5)
	body.add_child(core_glow)
	var core := Polygon2D.new()
	core.polygon = _ellipse_polygon(3.4, 4.2)
	core.color = Color(1.00, 0.18, 0.12, 1)   # glowing red chest core
	core.position = Vector2(0, -6.5)
	body.add_child(core)

	# Left arm (trailing side) — hangs at the body with an armored vambrace
	var left_shoulder := Vector2(-facing * 13.5, -10.0)
	var left_elbow := Vector2(-facing * 17.5, -1.5)
	var left_hand := Vector2(-facing * 16.0, 6.5)
	var l_upper := Polygon2D.new()
	l_upper.polygon = PackedVector2Array([
		left_shoulder + Vector2(-3.4, -1.8), left_shoulder + Vector2(3.4, -1.8),
		left_elbow + Vector2(3.0, 0.6), left_elbow + Vector2(-3.0, 0.6),
	])
	l_upper.color = Color(0.34, 0.06, 0.07, 1)   # dark red upper arm
	body.add_child(l_upper)
	var l_fore := Polygon2D.new()
	l_fore.polygon = PackedVector2Array([
		left_elbow + Vector2(-3.0, 0.4), left_elbow + Vector2(3.0, 0.4),
		left_hand + Vector2(2.6, -1.2), left_hand + Vector2(-2.6, -1.2),
	])
	l_fore.color = Color(0.42, 0.44, 0.50, 1)   # steel vambrace on the forearm
	body.add_child(l_fore)
	var l_hand := Polygon2D.new()
	l_hand.polygon = _ellipse_polygon(2.6, 2.4)
	l_hand.color = Color(0.12, 0.04, 0.05, 1)   # near-black gauntlet
	l_hand.position = left_hand + Vector2(0, 1.5)
	body.add_child(l_hand)

	# Right arm (leading side) — reaches toward the lance shaft and grips it
	var right_shoulder := Vector2(facing * 13.5, -10.0)
	var right_elbow := Vector2(facing * 19.5, -3.0)
	var grip := Vector2(facing * 15.0, -4.5)   # on the lance shaft (weapon node sits at facing*15, -8)
	var r_upper := Polygon2D.new()
	r_upper.polygon = PackedVector2Array([
		right_shoulder + Vector2(-3.4, -1.8), right_shoulder + Vector2(3.4, -1.8),
		right_elbow + Vector2(3.0, 0.6), right_elbow + Vector2(-3.0, 0.6),
	])
	r_upper.color = Color(0.34, 0.06, 0.07, 1)   # dark red upper arm
	body.add_child(r_upper)
	var r_fore := Polygon2D.new()
	r_fore.polygon = PackedVector2Array([
		right_elbow + Vector2(-3.0, 0.4), right_elbow + Vector2(3.0, 0.4),
		grip + Vector2(2.6, -1.4), grip + Vector2(-2.6, -1.4),
	])
	r_fore.color = Color(0.42, 0.44, 0.50, 1)   # steel vambrace on the forearm
	body.add_child(r_fore)
	var r_hand := Polygon2D.new()
	r_hand.polygon = _ellipse_polygon(3.0, 2.8)
	r_hand.color = Color(0.12, 0.04, 0.05, 1)   # near-black gauntlet on the shaft
	r_hand.position = grip + Vector2(0, 0.6)
	body.add_child(r_hand)

	# Red lance held to the leading side — long shaft with a bright red tip (polearm)
	var weapon := Node2D.new()
	weapon.position = Vector2(facing * 15, -8)
	body.add_child(weapon)
	var shaft := Line2D.new()
	shaft.points = PackedVector2Array([Vector2(0, 16), Vector2(0, -26)])
	shaft.width = 4.5
	shaft.default_color = Color(0.28, 0.08, 0.09, 1)   # dark red shaft
	weapon.add_child(shaft)
	var guard := Polygon2D.new()
	guard.polygon = PackedVector2Array([
		Vector2(-6.5, 3.0), Vector2(6.5, 3.0), Vector2(5.0, 6.4), Vector2(-5.0, 6.4),
	])
	guard.color = Color(0.55, 0.58, 0.65, 1)   # steel crossguard where the hand grips
	weapon.add_child(guard)
	var tip := Polygon2D.new()
	tip.polygon = PackedVector2Array([Vector2(-3.6, -26), Vector2(3.6, -26), Vector2(0, -38)])
	tip.color = Color(1.00, 0.20, 0.14, 1)   # bright red lance tip
	weapon.add_child(tip)
	var tip_glow := Polygon2D.new()
	tip_glow.polygon = PackedVector2Array([Vector2(-5.4, -26), Vector2(5.4, -26), Vector2(0, -40)])
	tip_glow.color = Color(1.00, 0.25, 0.16, 0.35)   # soft red glow around the tip
	weapon.add_child(tip_glow)
	weapon.move_child(tip, weapon.get_child_count() - 1)


func _find_player() -> Node2D:
	# Search for PlayerController in the scene tree
	var tree := get_tree()
	if tree == null:
		return null

	for node in tree.get_nodes_in_group("player"):
		if node is CharacterBody2D:
			return node as Node2D

	# Fallback: find by name or type
	for node in tree.get_root().get_children():
		if node is PlayerController:
			return node

	return null

func _ellipse_polygon(rx: float, ry: float, segments: int = 20) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments):
		var a := TAU * float(i) / float(segments)
		pts.append(Vector2(cos(a) * rx, sin(a) * ry))
	return pts
