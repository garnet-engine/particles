require "./simulator"

module Garnet::Particles
  class Instance
    private alias G = Garnet::Graphics

    # Renders all active emitters into a 2D `Garnet::Graphics::Drawing` using
    # one batched mesh draw per emitter (including connected ribbon strips).
    def to_drawing(*, origin_x : Float32 = 0_f32, origin_y : Float32 = 0_f32, pixels_per_unit : Float32 = 32_f32,
                   textures : Hash(String, Garnet::Graphics::Texture)? = nil, materials = nil) : Garnet::Graphics::Drawing
      ops = [] of Garnet::Graphics::DrawingOp
      @states.each do |state|
        next if state.particles.empty?
        mesh = if state.spec.render_mode.ribbon?
                 build_ribbon_mesh_2d(state.spec, state.particles, origin_x, origin_y, pixels_per_unit)
               else
                 build_quad_mesh_2d(state.spec, state.particles, origin_x, origin_y, pixels_per_unit)
               end
        next unless mesh
        tex = resolve_texture(state.spec.texture, textures)
        region = G::TextureRegion.new(tex)
        if materials && (id = state.spec.sprite_material) && (sprite = materials[id]?)
          mat = G::Material.new(region, tint: sprite.tint, effect: sprite.pass)
          blend = sprite.blend
        else
          mat = G::Material.new(region)
          blend = map_direct_blend(state.spec.blend)
        end
        draw = G::Draw.new(mesh, mat, blend: blend)
        ops << Garnet::Graphics::PrimitiveOp.new(Garnet::Graphics::MeshPrimitive.new(draw))
      end
      Garnet::Graphics::Drawing.new(ops)
    end

    # Renders all active emitters into single-draw batched `Garnet::Graphics::Draw3D`
    # items with 3D camera-facing billboards, soft depth feathering and HDR emissive tint.
    def to_draws_3d(transform : Garnet::Math::Mat4 = Garnet::Math::Mat4.identity, *,
                    camera_right : Garnet::Math::Vec3 = Garnet::Math::Vec3.new(1_f32, 0_f32, 0_f32),
                    camera_up : Garnet::Math::Vec3 = Garnet::Math::Vec3.new(0_f32, 1_f32, 0_f32),
                    textures : Hash(String, Garnet::Graphics::Texture)? = nil, materials = nil) : Array(Garnet::Graphics::Draw3D)
      draws = [] of Garnet::Graphics::Draw3D
      @states.each do |state|
        next if state.particles.empty?
        spec = state.spec
        shared = spec.material.try { |id| materials.try(&.[id]?) }
        mat, batched = batch_material(spec, shared, textures)
        mesh = if spec.render_mode.ribbon?
                 build_ribbon_mesh_3d(spec, state.particles, camera_right, batched)
               else
                 build_quad_mesh_3d(spec, state.particles, camera_right, camera_up, batched)
               end
        draws << G::Draw3D.new(mesh, transform, material: mat) if mesh
      end
      draws
    end

    private def batch_material(spec, shared : G::Material3D?, textures)
      unless shared
        tex = resolve_texture(spec.texture, textures)
        scale = spec.emissive_scale
        return {G::Material3D.new(tint: Garnet::Color.new(scale, scale, scale, 1_f32),
          texture: tex, alpha: map_alpha_3d(spec.blend), unlit: true, double_sided: true,
          casts_shadow: false, soft_depth: spec.soft_depth, depth_write: false), false}
      end
      if !shared.texture && spec.texture
        shared = shared.with_texture(resolve_texture(spec.texture, textures))
      end
      program = shared.program
      parameters = shared.parameters
      return {shared, false} unless program && parameters && (field = particle_field(program))
      # Styles 0..3 belong to the scene emitter. Higher styles opt into
      # per-vertex lifetime and seed, with the same one-based wire format.
      state = [0_f32, 0_f32, spec.emissive_scale, 5_f32 + spec.render_mode.value]
      {shared.with_program(program, parameters.with(field, state)), true}
    end

    private def particle_field(program)
      field = program.parameter_fields.last? || return
      return unless field.name == "mgParticleState" && field.type == "float4" && field.count.nil?
      return unless field.offset % 16 == 0 && field.offset.to_i64 + 16 == program.parameter_size
      program.parameter_fields.each_with_index do |other, index|
        break if index == program.parameter_fields.size - 1
        size = other.count ? other.stride.to_i64 * other.elements : other.size
        return if other.name == field.name || other.offset.to_i64 + size > field.offset
      end
      field
    end

    private def particle_streams(spec, particles, batched)
      streams = [] of G::Stream(Float32)
      return streams unless batched
      vertices = spec.render_mode.ribbon? ? 2 : 4
      state = Array(Float32).new(particles.size * vertices * 2)
      particles.each do |particle|
        age = particle.normalized_age
        vertices.times { state << age << particle.shader_seed }
      end
      streams << G::Stream(Float32).new(state)
      # When there is no flipbook the renderer aliases UV2 to UV0.
      if !spec.render_mode.ribbon? && (spec.tiles_x > 1 || spec.tiles_y > 1)
        local = Array(Float32).new(particles.size * 8)
        particles.size.times { local << 0_f32 << 1_f32 << 1_f32 << 1_f32 << 0_f32 << 0_f32 << 1_f32 << 0_f32 }
        streams << G::Stream(Float32).new(local)
      end
      streams
    end

    private def build_quad_mesh_2d(spec : EmitterSpec, list : Array(Particle),
                                   origin_x : Float32, origin_y : Float32, ppu : Float32) : Garnet::Graphics::Mesh?
      return if list.empty?
      positions = Array(Float32).new(list.size * 8)
      uvs = Array(Float32).new(list.size * 8)
      colors = Array(UInt32).new(list.size * 4)
      indices = Array(UInt32).new(list.size * 6)
      stretched = spec.render_mode.stretched_billboard?
      list.each_with_index do |part, idx|
        cx = origin_x + part.position.x * ppu
        cy = origin_y - part.position.y * ppu
        rx, ry, ux, uy = quad_axes_2d(part, part.size * ppu * 0.5_f32, stretched)
        positions << (cx - rx - ux) << (cy - ry - uy)
        positions << (cx + rx - ux) << (cy + ry - uy)
        positions << (cx - rx + ux) << (cy - ry + uy)
        positions << (cx + rx + ux) << (cy + ry + uy)
        u0, v0, u1, v1 = tile_uvs(spec, part.frame_index)
        uvs << u0 << v0 << u1 << v0 << u0 << v1 << u1 << v1
        packed = pack_rgba(part.color)
        4.times { colors << packed }
        base = (idx * 4).to_u32
        indices << base << (base + 1) << (base + 2) << (base + 2) << (base + 1) << (base + 3)
      end
      Garnet::Graphics::Mesh.new(
        Garnet::Graphics::Stream(Float32).new(positions),
        Garnet::Graphics::Stream(Float32).new(uvs),
        Garnet::Graphics::Stream(UInt32).new(indices),
        Garnet::Graphics::VertexTint.new(colors)
      )
    end

    private def quad_axes_2d(part : Particle, half : Float32, stretched : Bool) : Tuple(Float32, Float32, Float32, Float32)
      if stretched
        vx = part.velocity.x
        vy = -part.velocity.y
        speed = ::Math.hypot(vx, vy).to_f32
        if speed > 1e-5_f32
          dx = vx / speed
          dy = vy / speed
          half_len = half * (1_f32 + speed * 0.5_f32)
          return {dx * half_len, dy * half_len, -dy * half, dx * half}
        end
      end
      cos_r = ::Math.cos(part.rotation).to_f32
      sin_r = ::Math.sin(part.rotation).to_f32
      {cos_r * half, sin_r * half, -sin_r * half, cos_r * half}
    end

    private def build_ribbon_mesh_2d(spec : EmitterSpec, list : Array(Particle),
                                     origin_x : Float32, origin_y : Float32, ppu : Float32) : Garnet::Graphics::Mesh?
      return if list.size < 2
      positions = Array(Float32).new(list.size * 4)
      uvs = Array(Float32).new(list.size * 4)
      colors = Array(UInt32).new(list.size * 2)
      indices = Array(UInt32).new((list.size - 1) * 6)
      list.each_with_index do |part, idx|
        cx = origin_x + part.position.x * ppu
        cy = origin_y - part.position.y * ppu
        other = idx + 1 < list.size ? list[idx + 1] : list[idx - 1]
        dx = (other.position.x - part.position.x) * (idx + 1 < list.size ? 1_f32 : -1_f32)
        dy = -(other.position.y - part.position.y) * (idx + 1 < list.size ? 1_f32 : -1_f32)
        len = ::Math.hypot(dx, dy).to_f32
        nx = len > 1e-5_f32 ? -dy / len : 0_f32
        ny = len > 1e-5_f32 ? dx / len : 1_f32
        half = part.size * ppu * 0.5_f32
        v = idx.to_f32 / (list.size - 1).to_f32
        positions << (cx - nx * half) << (cy - ny * half) << (cx + nx * half) << (cy + ny * half)
        uvs << 0_f32 << v << 1_f32 << v
        packed = pack_rgba(part.color)
        colors << packed << packed
      end
      (list.size - 1).times do |idx|
        base = (idx * 2).to_u32
        indices << base << (base + 1) << (base + 2) << (base + 2) << (base + 1) << (base + 3)
      end
      Garnet::Graphics::Mesh.new(
        Garnet::Graphics::Stream(Float32).new(positions),
        Garnet::Graphics::Stream(Float32).new(uvs),
        Garnet::Graphics::Stream(UInt32).new(indices),
        Garnet::Graphics::VertexTint.new(colors)
      )
    end

    private def build_quad_mesh_3d(spec : EmitterSpec, list : Array(Particle),
                                   right : Garnet::Math::Vec3, up : Garnet::Math::Vec3, batched : Bool) : Garnet::Graphics::Mesh3D?
      return if list.empty?
      positions = Array(Float32).new(list.size * 12)
      uvs = Array(Float32).new(list.size * 8)
      colors = Array(Float32).new(list.size * 16)
      indices = Array(UInt32).new(list.size * 6)
      stretched = spec.render_mode.stretched_billboard?
      forward = right.cross(up)
      list.each_with_index do |part, idx|
        r_vec, u_vec = quad_axes_3d(part, part.size * 0.5_f32, right, up, forward, stretched)
        p0 = part.position - r_vec - u_vec
        p1 = part.position + r_vec - u_vec
        p2 = part.position - r_vec + u_vec
        p3 = part.position + r_vec + u_vec
        {p0, p1, p2, p3}.each { |corner| positions << corner.x << corner.y << corner.z }
        u0, v0, u1, v1 = tile_uvs(spec, part.frame_index)
        uvs << u0 << v1 << u1 << v1 << u0 << v0 << u1 << v0
        col = part.color
        4.times { colors << col.red << col.green << col.blue << col.alpha }
        base = (idx * 4).to_u32
        indices << base << (base + 1) << (base + 2) << (base + 2) << (base + 1) << (base + 3)
      end
      Garnet::Graphics::Mesh3D.new(
        Garnet::Graphics::Stream(Float32).new(positions),
        Garnet::Graphics::Stream(UInt32).new(indices),
        uvs: Garnet::Graphics::Stream(Float32).new(uvs),
        colors: Garnet::Graphics::Stream(Float32).new(colors),
        extra_uvs: particle_streams(spec, list, batched)
      )
    end

    private def quad_axes_3d(part : Particle, half : Float32, right : Garnet::Math::Vec3,
                             up : Garnet::Math::Vec3, forward : Garnet::Math::Vec3,
                             stretched : Bool) : Tuple(Garnet::Math::Vec3, Garnet::Math::Vec3)
      if stretched
        speed = part.velocity.length
        if speed > 1e-5_f32
          vel_dir = part.velocity * (1_f32 / speed)
          side = forward.cross(vel_dir)
          side_len = side.length
          if side_len > 1e-5_f32
            half_len = half * (1_f32 + speed * 0.5_f32)
            return {vel_dir * half_len, side * (half / side_len)}
          end
        end
      end
      cos_r = ::Math.cos(part.rotation).to_f32
      sin_r = ::Math.sin(part.rotation).to_f32
      {(right * cos_r + up * sin_r) * half, (up * cos_r - right * sin_r) * half}
    end

    private def build_ribbon_mesh_3d(spec : EmitterSpec, list : Array(Particle),
                                     side : Garnet::Math::Vec3, batched : Bool) : Garnet::Graphics::Mesh3D?
      return if list.size < 2
      positions = Array(Float32).new(list.size * 6)
      uvs = Array(Float32).new(list.size * 4)
      colors = Array(Float32).new(list.size * 8)
      indices = Array(UInt32).new((list.size - 1) * 6)
      list.each_with_index do |part, idx|
        half = part.size * 0.5_f32
        left = part.position - side * half
        right = part.position + side * half
        positions << left.x << left.y << left.z << right.x << right.y << right.z
        v = idx.to_f32 / (list.size - 1).to_f32
        uvs << 0_f32 << v << 1_f32 << v
        col = part.color
        2.times { colors << col.red << col.green << col.blue << col.alpha }
      end
      (list.size - 1).times do |idx|
        base = (idx * 2).to_u32
        indices << base << (base + 1) << (base + 2) << (base + 2) << (base + 1) << (base + 3)
      end
      Garnet::Graphics::Mesh3D.new(
        Garnet::Graphics::Stream(Float32).new(positions),
        Garnet::Graphics::Stream(UInt32).new(indices),
        uvs: Garnet::Graphics::Stream(Float32).new(uvs),
        colors: Garnet::Graphics::Stream(Float32).new(colors),
        extra_uvs: particle_streams(spec, list, batched)
      )
    end

    private def tile_uvs(spec : EmitterSpec, frame : Int32) : Tuple(Float32, Float32, Float32, Float32)
      return {0_f32, 0_f32, 1_f32, 1_f32} if spec.tiles_x == 1 && spec.tiles_y == 1
      col = frame % spec.tiles_x
      row = (frame // spec.tiles_x) % spec.tiles_y
      du = 1_f32 / spec.tiles_x
      dv = 1_f32 / spec.tiles_y
      {col * du, row * dv, (col + 1) * du, (row + 1) * dv}
    end

    private def resolve_texture(key : String?, textures : Hash(String, Garnet::Graphics::Texture)?) : Garnet::Graphics::Texture
      if key && textures && (found = textures[key]?)
        return found
      end
      Garnet::Graphics::Drawing.white
    end

    private def map_direct_blend(blend : BlendMode) : Garnet::Graphics::DirectBlend
      case blend
      when .alpha?    then Garnet::Graphics::DirectBlend::SourceOver
      when .additive? then Garnet::Graphics::DirectBlend::Additive
      else                 Garnet::Graphics::DirectBlend::Multiply
      end
    end

    private def map_alpha_3d(blend : BlendMode) : Garnet::Graphics::Alpha3D
      case blend
      when .alpha?    then Garnet::Graphics::Alpha3D::Blend
      when .additive? then Garnet::Graphics::Alpha3D::Additive
      else                 Garnet::Graphics::Alpha3D::Multiply
      end
    end

    private def pack_rgba(color : Garnet::Color) : UInt32
      r = (color.red.clamp(0_f32, 1_f32) * 255_f32).round.to_u32
      g = (color.green.clamp(0_f32, 1_f32) * 255_f32).round.to_u32
      b = (color.blue.clamp(0_f32, 1_f32) * 255_f32).round.to_u32
      a = (color.alpha.clamp(0_f32, 1_f32) * 255_f32).round.to_u32
      (r << 24) | (g << 16) | (b << 8) | a
    end
  end
end
