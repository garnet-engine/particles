require "spec"
require "../src/garnet-particles"

describe Garnet::Particles do
  it "simulates deterministically with seeded RNG and reproducible seek()" do
    spec = Garnet::Particles::EffectSpec.new(
      "Sparks",
      duration: 2.0_f32,
      seed: 99_u64,
      emitters: [
        Garnet::Particles::EmitterSpec.new(
          "sparks",
          rate: 30_f32,
          bursts: [Garnet::Particles::Burst.new(0_f32, 10)],
          shape: Garnet::Particles::ShapeKind::Cone,
          shape_radius: 0.4_f32,
          cone_angle: 35_f32,
          speed: Garnet::Particles::FloatRange.new(2_f32, 5_f32),
          gravity: Garnet::Math::Vec3.new(0_f32, -4_f32, 0_f32),
          drag: 0.2_f32,
          vortex_strength: 1.5_f32,
          turbulence_strength: 0.5_f32,
          tiles_x: 2,
          tiles_y: 2,
          blend: Garnet::Particles::BlendMode::Additive,
          soft_depth: 0.5_f32,
          emissive_scale: 2.0_f32
        ),
      ]
    )

    a = spec.instantiate(seed: 1234_u64)
    b = spec.instantiate(seed: 1234_u64)
    30.times do
      a.step(1_f32 / 60_f32)
      b.step(1_f32 / 60_f32)
    end
    a.particles("sparks").should eq(b.particles("sparks"))
    a.total_particles.should be > 10

    # Seeking reproduces identical state from any point.
    a.seek(0.5_f32)
    b.seek(0.5_f32)
    a.particles("sparks").should eq(b.particles("sparks"))
  end

  it "triggers sub-emitters on particle death and renders 2D, Ribbon and 3D draws" do
    rocket = Garnet::Particles::EmitterSpec.new(
      "rocket",
      rate: 0_f32,
      bursts: [Garnet::Particles::Burst.new(0_f32, 2)],
      lifetime: Garnet::Particles::FloatRange.new(0.2_f32, 0.2_f32),
      render_mode: Garnet::Particles::RenderMode::Ribbon,
      sub_emitters: [
        Garnet::Particles::SubEmitterSpec.new(Garnet::Particles::SubEmitterTrigger::OnDeath, "burst", count: 6),
      ]
    )
    burst = Garnet::Particles::EmitterSpec.new(
      "burst",
      rate: 0_f32,
      lifetime: Garnet::Particles::FloatRange.new(1.0_f32, 1.0_f32),
      shape: Garnet::Particles::ShapeKind::Sphere,
      shape_radius: 0.3_f32,
      blend: Garnet::Particles::BlendMode::Additive,
      soft_depth: 0.4_f32,
      emissive_scale: 3.0_f32
    )
    effect = Garnet::Particles::EffectSpec.new("Firework", duration: 2.0_f32, looping: false, emitters: [rocket, burst])
    inst = effect.instantiate(seed: 7_u64)
    inst.step(0.05_f32)
    inst.particles("rocket").size.should eq(2)
    inst.particles("burst").should be_empty
    # Ribbon emitter produces a single connected 2D and 3D mesh.
    inst.to_drawing.size.should eq(1)
    inst.to_draws_3d.size.should eq(1)

    # Advance past rocket lifetime so death sub-emitter fires 2 * 6 = 12 burst particles.
    5.times { inst.step(0.05_f32) }
    inst.particles("rocket").should be_empty
    inst.particles("burst").size.should eq(12)

    draws_3d = inst.to_draws_3d
    draws_3d.size.should eq(1)
    mat = draws_3d.first.material
    mat.alpha.should eq(Garnet::Graphics::Alpha3D::Additive)
    mat.soft_depth.should be_close(0.4_f32, 1e-5_f32)
    mat.reads_scene_depth?.should be_true
    mat.tint.red.should be_close(3.0_f32, 1e-5_f32)
  end

  it "round-trips .vfx.json documents and registers the vfx Content::Importer" do
    effect = Garnet::Particles::EffectSpec.new(
      "Campfire",
      duration: 3.0_f32,
      emitters: [
        Garnet::Particles::EmitterSpec.new(
          "flames",
          rate: 45_f32,
          shape: Garnet::Particles::ShapeKind::Circle,
          shape_radius: 0.6_f32,
          blend: Garnet::Particles::BlendMode::Additive,
          texture: "textures/flame.png",
          tiles_x: 4,
          tiles_y: 2,
          flipbook_fps: 12_f32
        ),
      ]
    )
    parsed = Garnet::Particles::EffectSpec.from_json(effect.to_json)
    parsed.name.should eq("Campfire")
    parsed.duration.should be_close(3.0_f32, 1e-5_f32)
    parsed.emitters.size.should eq(1)
    em = parsed.emitters.first
    em.shape.should eq(Garnet::Particles::ShapeKind::Circle)
    em.tiles_x.should eq(4)
    em.tiles_y.should eq(2)
    em.texture.should eq("textures/flame.png")

    Garnet::Content::Importer.default?("vfx").should_not be_nil
    loaded = Garnet::Particles::EffectSpec.load(Garnet::Content::MemorySource.new(effect.to_json.to_slice))
    loaded.name.should eq("Campfire")
  end

  it "stretches quads along velocity in StretchedBillboard mode for 2D and 3D" do
    make_effect = ->(mode : Garnet::Particles::RenderMode) do
      Garnet::Particles::EffectSpec.new(
        "Streak",
        duration: 1.0_f32,
        looping: false,
        emitters: [
          Garnet::Particles::EmitterSpec.new(
            "streak",
            rate: 0_f32,
            bursts: [Garnet::Particles::Burst.new(0_f32, 1)],
            direction: Garnet::Math::Vec3.new(1_f32, 0_f32, 0_f32),
            spread: 0_f32,
            speed: Garnet::Particles::FloatRange.new(6_f32, 6_f32),
            gravity: Garnet::Math::Vec3.zero,
            size_curve: [Garnet::Particles::FloatKeyframe.new(0_f32, 1_f32)],
            render_mode: mode
          ),
        ]
      )
    end

    regular = make_effect.call(Garnet::Particles::RenderMode::Billboard).instantiate(seed: 1_u64)
    stretched = make_effect.call(Garnet::Particles::RenderMode::StretchedBillboard).instantiate(seed: 1_u64)
    regular.step(0.016_f32)
    stretched.step(0.016_f32)

    # 3D quad extents along X (velocity axis) vs Y (perpendicular)
    reg_3d = regular.to_draws_3d.first.mesh.positions.to_a
    str_3d = stretched.to_draws_3d.first.mesh.positions.to_a
    reg_x = reg_3d.each_slice(3).minmax_of(&.[0])
    str_x = str_3d.each_slice(3).minmax_of(&.[0])
    str_y = str_3d.each_slice(3).minmax_of(&.[1])
    (str_x[1] - str_x[0]).should be > (reg_x[1] - reg_x[0]) * 3.0_f32
    (str_y[1] - str_y[0]).should be_close(1.0_f32, 1e-4_f32)

    # 2D quad extents along X vs Y
    reg_2d = [] of Float32
    regular.to_drawing(pixels_per_unit: 10_f32).first.as(Garnet::Graphics::PrimitiveOp).primitive.each_draw do |draw|
      reg_2d = draw.mesh.positions.to_a
    end
    str_2d = [] of Float32
    stretched.to_drawing(pixels_per_unit: 10_f32).first.as(Garnet::Graphics::PrimitiveOp).primitive.each_draw do |draw|
      str_2d = draw.mesh.positions.to_a
    end
    reg_2dx = reg_2d.each_slice(2).minmax_of(&.[0])
    str_2dx = str_2d.each_slice(2).minmax_of(&.[0])
    str_2dy = str_2d.each_slice(2).minmax_of(&.[1])
    (str_2dx[1] - str_2dx[0]).should be > (reg_2dx[1] - reg_2dx[0]) * 3.0_f32
    (str_2dy[1] - str_2dy[0]).should be_close(10.0_f32, 1e-3_f32)
  end

  it "maps BlendMode::Multiply to Alpha3D::Multiply in 3D draws" do
    effect = Garnet::Particles::EffectSpec.new(
      "Smoke",
      duration: 1.0_f32,
      emitters: [
        Garnet::Particles::EmitterSpec.new(
          "smoke",
          rate: 0_f32,
          bursts: [Garnet::Particles::Burst.new(0_f32, 1)],
          blend: Garnet::Particles::BlendMode::Multiply
        ),
      ]
    )
    inst = effect.instantiate(seed: 3_u64)
    inst.step(0.016_f32)
    inst.to_draws_3d.first.material.alpha.should eq(Garnet::Graphics::Alpha3D::Multiply)
  end
end

private alias FX = Garnet::Particles
private alias PG = Garnet::Graphics

private struct BatchParameters
  SIZE   = 32
  FIELDS = [
    PG::ShaderField.new("strength", "float", 0),
    PG::ShaderField.new("mgParticleState", "float4", 16),
  ]
end

private record SpritePass, pass : PG::CanvasShaderPass, tint : Garnet::Color, blend : PG::DirectBlend

describe "VFX material batches" do
  it "keeps one draw, stable random seeds, independent ages and flipbook UVs across replay" do
    program = PG::Fragment3D.new(PG::Shaders::FireParticle::FIRE_PARTICLE_FRAGMENT, BatchParameters)
    strength, state = program.parameter_fields
    params = PG::ShaderParameters.zeroed(32).with(strength, [0.4_f32])
    shared = PG::Material3D.new(alpha: :additive, program: program, parameters: params)
    FX::RenderMode.values.each do |mode|
      emitter = FX::EmitterSpec.new("mist", rate: 0, render_mode: mode,
        bursts: [FX::Burst.new(0_f32, 2), FX::Burst.new(0.15_f32, 1)],
        lifetime: FX::FloatRange.new(1_f32, 1_f32), texture: "atlas", tiles_x: 2,
        material: "mist.fx", emissive_scale: 2)
      effect = FX::EffectSpec.from_json(FX::EffectSpec.new(emitters: [emitter]).to_json)
      inst = effect.instantiate
      inst.step(0.1_f32)
      inst.step(0.1_f32)
      materials = {"mist.fx" => shared}
      tex = PG::Drawing.white
      draws = inst.to_draws_3d(materials: materials, textures: {"atlas" => tex})
      draws.size.should eq(1)
      draw = draws.first
      draw.material.texture.should eq(tex)
      draw.material.alpha.additive?.should be_true
      draw.material.parameters.should_not(be_nil).values(strength).should eq([0.4_f32])
      draw.material.parameters.should_not(be_nil).values(state).should eq([0_f32, 0_f32, 2_f32, 5_f32 + mode.value])
      params.values(state).should eq([0_f32] * 4)
      particles = inst.particles("mist")
      particles.size.should eq(3)
      particles.map(&.shader_seed).uniq!.size.should eq(3)
      particles.first.normalized_age.should be > particles.last.normalized_age
      stream = draw.mesh.extra_uvs.first.to_a
      stream.should eq(particles.flat_map { |particle| [particle.normalized_age, particle.shader_seed] * (mode.ribbon? ? 2 : 4) })
      unless mode.ribbon?
        draw.mesh.extra_uvs[1].to_a.first(8).should eq([0, 1, 1, 1, 0, 0, 1, 0])
        draw.mesh.uvs.should_not(be_nil).to_a.should_not eq(draw.mesh.extra_uvs[1].to_a)
      end
      inst.seek(0.2_f32, step_size: 0.1_f32)
      inst.to_draws_3d(materials: materials).first.mesh.extra_uvs.first.to_a.should eq(stream)
      materials.clear
      inst.to_draws_3d(materials: materials).first.mesh.extra_uvs.should be_empty
      inst.to_draws_3d.first.material.program.should be_nil
    end
  end

  it "uses the shared sprite pass without replacing the emitter texture or splitting a draw" do
    emitter = FX::EmitterSpec.new(rate: 0, texture: "atlas", sprite_material: "glow", bursts: [FX::Burst.new(0_f32, 3)])
    inst = FX::EffectSpec.from_json(FX::EffectSpec.new(emitters: [emitter]).to_json).instantiate
    inst.step(0.1_f32)
    tex = PG::Texture.new(PG::Image.new(2, 1, Bytes.new(8, 255_u8)))
    pass = PG::CanvasShaderPass.new(PG::Fragment2D.custom("glow"))
    tint = Garnet::Color.new(1, 0.5, 0.5, 1)
    sprite = SpritePass.new(pass, tint, PG::DirectBlend::Additive)
    drawing = inst.to_drawing(materials: {"glow" => sprite}, textures: {"atlas" => tex})
    drawing.size.should eq(1)
    drawing[0].as(PG::PrimitiveOp).primitive.each_draw do |draw|
      draw.material.region.texture.should eq(tex)
      draw.material.effect.should be(pass)
      draw.material.tint.should eq(tint)
      draw.blend.additive?.should be_true
    end
    inst.to_drawing(materials: {} of String => SpritePass)[0].as(PG::PrimitiveOp).primitive.each_draw do |draw|
      draw.material.effect.should be_nil
    end
    expect_raises(ArgumentError, /blank/) { FX::EmitterSpec.new(material: " ") }
    expect_raises(ArgumentError, /sprite_material/) do
      FX::EffectSpec.from_json(%({"emitters":[{"sprite_material":5}]}))
    end
  end
end
