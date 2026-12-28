require "./spec"

module Garnet::Particles
  # Deterministic SplitMix64 PRNG for bit-identical VFX simulation across runs.
  struct DeterministicRng
    @state : UInt64

    def initialize(seed : UInt64 = 1_u64)
      @state = seed == 0_u64 ? 0x9E3779B97F4A7C15_u64 : seed
    end

    def next_u64 : UInt64
      @state &+= 0x9E3779B97F4A7C15_u64
      val = @state
      val = (val ^ (val >> 30)) &* 0xBF58476D1CE4E5B9_u64
      val = (val ^ (val >> 27)) &* 0x94D049BB133111EB_u64
      val ^ (val >> 31)
    end

    def next_f32 : Float32
      ((next_u64 >> 40).to_f32) / 16_777_216_f32
    end

    def range(min : Float32, max : Float32) : Float32
      return min if (max - min).abs <= 1e-7_f32
      min + (max - min) * next_f32
    end

    def range(bounds : FloatRange) : Float32
      range(bounds.min, bounds.max)
    end
  end

  struct Particle
    property position : Garnet::Math::Vec3
    property velocity : Garnet::Math::Vec3
    property age : Float32
    property lifetime : Float32
    property rotation : Float32
    property rotation_speed : Float32
    property size : Float32
    property color : Garnet::Color
    property frame_index : Int32
    getter shader_seed : Float32

    def initialize(@position, @velocity, @lifetime, @rotation = 0_f32, @rotation_speed = 0_f32,
                   @size = 0.25_f32, @color = Garnet::Color::WHITE, @shader_seed = 0_f32)
      @age = 0_f32
      @frame_index = 0
    end

    def normalized_age : Float32
      @lifetime > 1e-6_f32 ? (@age / @lifetime).clamp(0_f32, 1_f32) : 1_f32
    end

    def alive? : Bool
      @age < @lifetime
    end
  end

  private class EmitterState
    getter spec : EmitterSpec
    getter particles : Array(Particle)
    property spawn_accumulator : Float32 = 0_f32
    property rng : DeterministicRng
    @shader_rng : DeterministicRng

    def initialize(@spec : EmitterSpec, seed : UInt64)
      @particles = Array(Particle).new(@spec.max_particles)
      @rng = DeterministicRng.new(seed)
      @shader_rng = DeterministicRng.new(seed ^ 0xd1b54a32d192ed03_u64)
    end

    # Never consume simulation randomness for rendering.
    def next_shader_seed : Float32
      @shader_rng.next_f32
    end

    def reset(seed : UInt64) : Nil
      @particles.clear
      @spawn_accumulator = 0_f32
      @rng = DeterministicRng.new(seed)
      @shader_rng = DeterministicRng.new(seed ^ 0xd1b54a32d192ed03_u64)
    end
  end

  private record SubSpawn, target : String, origin : Garnet::Math::Vec3, inherited_velocity : Garnet::Math::Vec3, count : Int32

  # Live deterministic particle effect instance supporting fixed-step simulation,
  # timeline scrubbing (`seek`), bursts, sub-emitters, ribbons and parallel updates.
  class Instance
    getter effect : EffectSpec
    getter seed : UInt64
    getter time : Float32 = 0_f32
    @states : Array(EmitterState)
    @by_name : Hash(String, EmitterState)

    def initialize(@effect : EffectSpec, @seed : UInt64 = @effect.seed)
      @states = @effect.emitters.map_with_index do |emitter, idx|
        EmitterState.new(emitter, @seed ^ ((idx + 1).to_u64 &* 0x9E3779B97F4A7C15_u64))
      end
      @by_name = @states.to_h { |state| {state.spec.name, state} }
    end

    def reset(new_seed : UInt64 = @seed) : Nil
      @seed = new_seed
      @time = 0_f32
      @states.each_with_index do |state, idx|
        state.reset(@seed ^ ((idx + 1).to_u64 &* 0x9E3779B97F4A7C15_u64))
      end
    end

    def total_particles : Int32
      @states.sum(&.particles.size)
    end

    def particles(emitter_name : String) : Array(Particle)
      @by_name[emitter_name]?.try(&.particles.dup) || [] of Particle
    end

    def emitter_states : Array(Tuple(EmitterSpec, Array(Particle)))
      @states.map { |state| {state.spec, state.particles} }
    end

    # Advances the effect deterministically by *delta* seconds, optionally
    # splitting independent emitter integration onto *jobs*.
    def step(delta : Float32, *, jobs : Garnet::Jobs? = nil) : Nil
      raise ArgumentError.new("Particle step delta must be finite and nonnegative") unless delta.finite? && delta >= 0
      return if delta == 0_f32

      prev_time = @time
      next_time = prev_time + delta
      sub_spawns = [] of SubSpawn

      integrate_emitters(delta, sub_spawns, jobs)
      spawn_emitters(prev_time, next_time, delta, sub_spawns)
      process_sub_spawns(sub_spawns)

      @time = @effect.looping? ? (next_time % @effect.duration) : next_time
    end

    # Scrubs deterministically to *target_time* in fixed *step_size* increments.
    def seek(target_time : Float32, *, step_size : Float32 = 1_f32 / 60_f32) : Nil
      raise ArgumentError.new("Seek time must be nonnegative") unless target_time.finite? && target_time >= 0
      reset(@seed)
      remaining = target_time
      while remaining > 1e-6_f32
        dt = remaining < step_size ? remaining : step_size
        step(dt)
        remaining -= dt
      end
    end

    private def integrate_emitters(delta : Float32, sub_spawns : Array(SubSpawn), jobs : Garnet::Jobs?) : Nil
      if jobs && @states.size > 1
        per_emitter = Array(Array(SubSpawn)).new(@states.size) { [] of SubSpawn }
        jobs.parallel_for(@states.size, chunk_size: 1) do |range, _worker|
          range.each { |idx| integrate_state(@states[idx], delta, per_emitter[idx]) }
        end
        per_emitter.each { |list| sub_spawns.concat(list) }
      else
        @states.each { |state| integrate_state(state, delta, sub_spawns) }
      end
    end

    private def integrate_state(state : EmitterState, delta : Float32, sub_spawns : Array(SubSpawn)) : Nil
      spec = state.spec
      tiles = spec.tiles_x * spec.tiles_y
      write_idx = 0
      state.particles.size.times do |idx|
        part = state.particles[idx]
        part.age += delta
        unless part.alive?
          emit_death_subs(spec, part, sub_spawns)
          next
        end
        update_kinematics(spec, part, delta)
        norm = part.normalized_age
        part.size = spec.sample_size(norm)
        part.color = spec.sample_color(norm)
        part.frame_index = compute_flipbook_frame(spec, part, tiles)
        state.particles[write_idx] = part
        write_idx += 1
      end
      state.particles.truncate(0, write_idx)
    end

    private def update_kinematics(spec : EmitterSpec, part : Particle, delta : Float32) : Nil
      vel = part.velocity + spec.gravity * delta
      if spec.vortex_strength.abs > 1e-5_f32
        pos = part.position
        vel = vel + Garnet::Math::Vec3.new(-pos.z, 0_f32, pos.x) * (spec.vortex_strength * delta)
      end
      if spec.turbulence_strength > 1e-5_f32
        freq = spec.turbulence_frequency
        px = part.position.x * freq + @time
        py = part.position.y * freq + @time
        pz = part.position.z * freq + @time
        turb = Garnet::Math::Vec3.new(::Math.sin(py).to_f32, ::Math.cos(pz).to_f32, ::Math.sin(px).to_f32)
        vel = vel + turb * (spec.turbulence_strength * delta)
      end
      if spec.drag > 1e-5_f32
        damp = (1_f32 - spec.drag * delta).clamp(0_f32, 1_f32)
        vel = vel * damp
      end
      part.velocity = vel
      part.position = part.position + vel * delta
      part.rotation += part.rotation_speed * delta
    end

    private def compute_flipbook_frame(spec : EmitterSpec, part : Particle, tiles : Int32) : Int32
      return 0 if tiles <= 1
      if spec.flipbook_fps > 0_f32
        (part.age * spec.flipbook_fps).floor.to_i % tiles
      else
        (part.normalized_age * (tiles - 1)).floor.to_i.clamp(0, tiles - 1)
      end
    end

    private def spawn_emitters(prev_time : Float32, next_time : Float32, delta : Float32, sub_spawns : Array(SubSpawn)) : Nil
      emitting = @effect.looping? || prev_time < @effect.duration
      return unless emitting
      @states.each do |state|
        spec = state.spec
        next unless spec.enabled?
        state.spawn_accumulator += spec.rate * delta
        count = state.spawn_accumulator.floor.to_i
        state.spawn_accumulator -= count
        count += burst_count_in_window(spec, prev_time, next_time)
        count.times { spawn_one(state, Garnet::Math::Vec3.zero, Garnet::Math::Vec3.zero, sub_spawns) }
      end
    end

    private def burst_count_in_window(spec : EmitterSpec, prev_time : Float32, next_time : Float32) : Int32
      total = 0
      spec.bursts.each do |burst|
        burst.cycles.times do |cycle|
          trigger_t = burst.time + burst.interval * cycle
          hit = (prev_time == 0_f32 && trigger_t == 0_f32) || (trigger_t > prev_time && trigger_t <= next_time)
          total += burst.count if hit
        end
      end
      total
    end

    private def process_sub_spawns(sub_spawns : Array(SubSpawn)) : Nil
      sub_spawns.each do |req|
        next unless state = @by_name[req.target]?
        req.count.times { spawn_one(state, req.origin, req.inherited_velocity, nil) }
      end
    end

    private def emit_death_subs(spec : EmitterSpec, part : Particle, sub_spawns : Array(SubSpawn)) : Nil
      spec.sub_emitters.each do |sub|
        next unless sub.trigger.on_death?
        sub_spawns << SubSpawn.new(sub.target, part.position, part.velocity * sub.inherit_velocity, sub.count)
      end
    end

    private def spawn_one(state : EmitterState, origin : Garnet::Math::Vec3,
                          inherited_vel : Garnet::Math::Vec3, sub_spawns : Array(SubSpawn)?) : Nil
      spec = state.spec
      return if state.particles.size >= spec.max_particles
      rng = state.rng
      offset = sample_shape_offset(spec, pointerof(rng))
      dir = sample_direction(spec, pointerof(rng))
      spd = rng.range(spec.speed)
      life = rng.range(spec.lifetime)
      rot = rng.range(spec.initial_rotation)
      rot_spd = rng.range(spec.rotation_speed)
      state.rng = rng

      part = Particle.new(
        position: origin + offset,
        velocity: dir * spd + inherited_vel,
        lifetime: life,
        rotation: rot,
        rotation_speed: rot_spd,
        size: spec.sample_size(0_f32),
        color: spec.sample_color(0_f32),
        shader_seed: state.next_shader_seed
      )
      state.particles << part
      if subs = sub_spawns
        spec.sub_emitters.each do |sub|
          next unless sub.trigger.on_birth?
          subs << SubSpawn.new(sub.target, part.position, part.velocity * sub.inherit_velocity, sub.count)
        end
      end
    end

    private def sample_shape_offset(spec : EmitterSpec, rng : Pointer(DeterministicRng)) : Garnet::Math::Vec3
      case spec.shape
      when .point?
        Garnet::Math::Vec3.zero
      when .sphere?
        theta = rng.value.next_f32 * 2_f32 * ::Math::PI.to_f32
        phi = ::Math.acos(2_f32 * rng.value.next_f32 - 1_f32).to_f32
        rad = spec.shell_only? ? spec.shape_radius : spec.shape_radius * (rng.value.next_f32 ** (1.0 / 3.0)).to_f32
        Garnet::Math::Vec3.new(
          rad * ::Math.sin(phi).to_f32 * ::Math.cos(theta).to_f32,
          rad * ::Math.cos(phi).to_f32,
          rad * ::Math.sin(phi).to_f32 * ::Math.sin(theta).to_f32
        )
      when .box?
        ex = spec.shape_extents
        Garnet::Math::Vec3.new(
          (rng.value.next_f32 - 0.5_f32) * ex.x,
          (rng.value.next_f32 - 0.5_f32) * ex.y,
          (rng.value.next_f32 - 0.5_f32) * ex.z
        )
      when .circle?, .cone?
        theta = rng.value.next_f32 * 2_f32 * ::Math::PI.to_f32
        rad = spec.shell_only? ? spec.shape_radius : spec.shape_radius * ::Math.sqrt(rng.value.next_f32).to_f32
        Garnet::Math::Vec3.new(::Math.cos(theta).to_f32 * rad, 0_f32, ::Math.sin(theta).to_f32 * rad)
      else
        Garnet::Math::Vec3.zero
      end
    end

    private def sample_direction(spec : EmitterSpec, rng : Pointer(DeterministicRng)) : Garnet::Math::Vec3
      base = spec.direction.length_squared > 1e-8_f32 ? spec.direction.normalized : Garnet::Math::Vec3.new(0_f32, 1_f32, 0_f32)
      spread_deg = spec.shape.cone? ? {spec.spread, spec.cone_angle}.max : spec.spread
      return base if spread_deg <= 1e-4_f32
      max_rad = spread_deg * ::Math::PI.to_f32 / 180_f32
      angle = rng.value.next_f32 * max_rad
      azimuth = rng.value.next_f32 * 2_f32 * ::Math::PI.to_f32
      ref = base.y.abs < 0.9_f32 ? Garnet::Math::Vec3.new(0_f32, 1_f32, 0_f32) : Garnet::Math::Vec3.new(1_f32, 0_f32, 0_f32)
      tangent = base.cross(ref).normalized
      bitangent = base.cross(tangent).normalized
      sin_a = ::Math.sin(angle).to_f32
      (base * ::Math.cos(angle).to_f32 +
        tangent * (sin_a * ::Math.cos(azimuth).to_f32) +
        bitangent * (sin_a * ::Math.sin(azimuth).to_f32)).normalized
    end
  end
end
