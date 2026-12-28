module Garnet::Particles
  SCHEMA = "garnet-vfx-v1"

  enum ShapeKind
    Point
    Sphere
    Box
    Cone
    Circle

    def to_wire : String
      to_s.downcase
    end

    def self.from_wire(raw : String) : self
      case raw.downcase
      when "point"  then Point
      when "sphere" then Sphere
      when "box"    then Box
      when "cone"   then Cone
      when "circle" then Circle
      else               raise ArgumentError.new("Unknown emitter shape #{raw.inspect}")
      end
    end
  end

  enum RenderMode
    Billboard
    StretchedBillboard
    Ribbon

    def to_wire : String
      case self
      when .billboard?           then "billboard"
      when .stretched_billboard? then "stretched"
      else                            "ribbon"
      end
    end

    def self.from_wire(raw : String) : self
      case raw.downcase
      when "billboard"                        then Billboard
      when "stretched", "stretched_billboard" then StretchedBillboard
      when "ribbon"                           then Ribbon
      else                                         raise ArgumentError.new("Unknown render mode #{raw.inspect}")
      end
    end
  end

  enum BlendMode
    Alpha
    Additive
    Multiply

    def to_wire : String
      to_s.downcase
    end

    def self.from_wire(raw : String) : self
      case raw.downcase
      when "alpha", "blend"  then Alpha
      when "additive", "add" then Additive
      when "multiply", "mul" then Multiply
      else                        raise ArgumentError.new("Unknown blend mode #{raw.inspect}")
      end
    end
  end

  enum SubEmitterTrigger
    OnBirth
    OnDeath

    def to_wire : String
      on_birth? ? "birth" : "death"
    end

    def self.from_wire(raw : String) : self
      case raw.downcase
      when "birth", "on_birth" then OnBirth
      when "death", "on_death" then OnDeath
      else                          raise ArgumentError.new("Unknown sub-emitter trigger #{raw.inspect}")
      end
    end
  end

  struct FloatRange
    getter min : Float32
    getter max : Float32

    def initialize(min : Number, max : Number = min)
      @min = min.to_f32
      @max = max.to_f32
      unless @min.finite? && @max.finite? && @min <= @max
        raise ArgumentError.new("Invalid range #{@min}..#{@max}")
      end
    end

    def to_json_array : Array(Float32)
      [@min, @max]
    end
  end

  struct Burst
    getter time : Float32
    getter count : Int32
    getter cycles : Int32
    getter interval : Float32

    def initialize(time : Number, @count : Int32, @cycles : Int32 = 1, interval : Number = 0.0_f32)
      @time = time.to_f32
      @interval = interval.to_f32
      raise ArgumentError.new("Burst time must be nonnegative") unless @time.finite? && @time >= 0
      raise ArgumentError.new("Burst count must be positive") unless @count > 0
      raise ArgumentError.new("Burst cycles must be positive") unless @cycles > 0
      raise ArgumentError.new("Burst interval must be nonnegative") unless @interval.finite? && @interval >= 0
    end
  end

  struct FloatKeyframe
    getter time : Float32
    getter value : Float32

    def initialize(time : Number, value : Number)
      @time = time.to_f32.clamp(0_f32, 1_f32)
      @value = value.to_f32
      raise ArgumentError.new("Keyframe value must be finite") unless @value.finite?
    end
  end

  struct ColorKeyframe
    getter time : Float32
    getter color : Garnet::Color

    def initialize(time : Number, @color : Garnet::Color)
      @time = time.to_f32.clamp(0_f32, 1_f32)
    end
  end

  struct SubEmitterSpec
    getter trigger : SubEmitterTrigger
    getter target : String
    getter count : Int32
    getter inherit_velocity : Float32

    def initialize(@trigger : SubEmitterTrigger, @target : String, @count : Int32 = 1,
                   inherit_velocity : Number = 0.0_f32)
      @inherit_velocity = inherit_velocity.to_f32
      raise ArgumentError.new("Sub-emitter target must not be empty") if @target.strip.empty?
      raise ArgumentError.new("Sub-emitter count must be positive") unless @count > 0
    end
  end

  struct EmitterSpec
    getter name : String
    getter rate : Float32
    getter bursts : Array(Burst)
    getter max_particles : Int32
    getter shape : ShapeKind
    getter shape_radius : Float32
    getter shape_extents : Garnet::Math::Vec3
    getter cone_angle : Float32
    getter? shell_only : Bool
    getter lifetime : FloatRange
    getter speed : FloatRange
    getter direction : Garnet::Math::Vec3
    getter spread : Float32
    getter gravity : Garnet::Math::Vec3
    getter drag : Float32
    getter vortex_strength : Float32
    getter turbulence_strength : Float32
    getter turbulence_frequency : Float32
    getter initial_rotation : FloatRange
    getter rotation_speed : FloatRange
    getter size_curve : Array(FloatKeyframe)
    getter color_curve : Array(ColorKeyframe)
    getter tiles_x : Int32
    getter tiles_y : Int32
    getter flipbook_fps : Float32
    getter render_mode : RenderMode
    getter blend : BlendMode
    getter soft_depth : Float32
    getter emissive_scale : Float32
    getter texture : String?
    getter material : String?
    getter sprite_material : String?
    getter sub_emitters : Array(SubEmitterSpec)
    getter? enabled : Bool

    def initialize(@name : String = "default", *,
                   rate : Number = 20_f32,
                   @bursts : Array(Burst) = [] of Burst,
                   @max_particles : Int32 = 512,
                   @shape : ShapeKind = ShapeKind::Point,
                   shape_radius : Number = 0.5_f32,
                   @shape_extents : Garnet::Math::Vec3 = Garnet::Math::Vec3.new(1_f32, 1_f32, 1_f32),
                   cone_angle : Number = 25_f32,
                   @shell_only : Bool = false,
                   @lifetime : FloatRange = FloatRange.new(0.8_f32, 1.2_f32),
                   @speed : FloatRange = FloatRange.new(2_f32, 4_f32),
                   @direction : Garnet::Math::Vec3 = Garnet::Math::Vec3.new(0_f32, 1_f32, 0_f32),
                   spread : Number = 15_f32,
                   @gravity : Garnet::Math::Vec3 = Garnet::Math::Vec3.new(0_f32, -2_f32, 0_f32),
                   drag : Number = 0_f32,
                   vortex_strength : Number = 0_f32,
                   turbulence_strength : Number = 0_f32,
                   turbulence_frequency : Number = 1_f32,
                   @initial_rotation : FloatRange = FloatRange.new(0_f32, 0_f32),
                   @rotation_speed : FloatRange = FloatRange.new(0_f32, 0_f32),
                   @size_curve : Array(FloatKeyframe) = [FloatKeyframe.new(0_f32, 0.25_f32), FloatKeyframe.new(1_f32, 0.05_f32)],
                   @color_curve : Array(ColorKeyframe) = [
                     ColorKeyframe.new(0_f32, Garnet::Color::WHITE),
                     ColorKeyframe.new(1_f32, Garnet::Color.new(1_f32, 1_f32, 1_f32, 0_f32)),
                   ],
                   @tiles_x : Int32 = 1,
                   @tiles_y : Int32 = 1,
                   flipbook_fps : Number = 0_f32,
                   @render_mode : RenderMode = RenderMode::Billboard,
                   @blend : BlendMode = BlendMode::Alpha,
                   soft_depth : Number = 0_f32,
                   emissive_scale : Number = 1_f32,
                   @texture : String? = nil,
                   @sub_emitters : Array(SubEmitterSpec) = [] of SubEmitterSpec,
                   @enabled : Bool = true,
                   @material : String? = nil,
                   @sprite_material : String? = nil)
      @rate = rate.to_f32
      @shape_radius = shape_radius.to_f32
      @cone_angle = cone_angle.to_f32
      @spread = spread.to_f32
      @drag = drag.to_f32
      @vortex_strength = vortex_strength.to_f32
      @turbulence_strength = turbulence_strength.to_f32
      @turbulence_frequency = turbulence_frequency.to_f32
      @flipbook_fps = flipbook_fps.to_f32
      @soft_depth = soft_depth.to_f32
      @emissive_scale = emissive_scale.to_f32
      validate!
    end

    def validate! : Nil
      raise ArgumentError.new("Emitter name must not be empty") if @name.strip.empty?
      raise ArgumentError.new("max_particles must be in 1..65536") unless (1..65536).includes?(@max_particles)
      raise ArgumentError.new("tiles_x and tiles_y must be positive") unless @tiles_x >= 1 && @tiles_y >= 1
      raise ArgumentError.new("Material reference must not be blank") if @material.try(&.blank?) || @sprite_material.try(&.blank?)
      validate_nonneg!("rate", @rate)
      validate_nonneg!("drag", @drag)
      validate_nonneg!("soft_depth", @soft_depth)
      validate_nonneg!("emissive_scale", @emissive_scale)
    end

    private def validate_nonneg!(label : String, value : Float32) : Nil
      raise ArgumentError.new("#{label} must be finite and nonnegative") unless value.finite? && value >= 0
    end

    def sample_size(normalized_age : Float32) : Float32
      return 0.25_f32 if @size_curve.empty?
      t = normalized_age.clamp(0_f32, 1_f32)
      return @size_curve.first.value if t <= @size_curve.first.time
      return @size_curve.last.value if t >= @size_curve.last.time
      (@size_curve.size - 1).times do |idx|
        left = @size_curve[idx]
        right = @size_curve[idx + 1]
        next unless t <= right.time
        span = right.time - left.time
        frac = span > 1e-6_f32 ? (t - left.time) / span : 0_f32
        return left.value + (right.value - left.value) * frac
      end
      @size_curve.last.value
    end

    def sample_color(normalized_age : Float32) : Garnet::Color
      return Garnet::Color::WHITE if @color_curve.empty?
      t = normalized_age.clamp(0_f32, 1_f32)
      return @color_curve.first.color if t <= @color_curve.first.time
      return @color_curve.last.color if t >= @color_curve.last.time
      (@color_curve.size - 1).times do |idx|
        left = @color_curve[idx]
        right = @color_curve[idx + 1]
        next unless t <= right.time
        span = right.time - left.time
        frac = span > 1e-6_f32 ? (t - left.time) / span : 0_f32
        lc = left.color
        rc = right.color
        return Garnet::Color.new(
          lc.red + (rc.red - lc.red) * frac,
          lc.green + (rc.green - lc.green) * frac,
          lc.blue + (rc.blue - lc.blue) * frac,
          lc.alpha + (rc.alpha - lc.alpha) * frac
        )
      end
      @color_curve.last.color
    end
  end

  # Versioned `.vfx.json` particle effect asset (`garnet-vfx-v1`).
  class EffectSpec
    getter name : String
    getter duration : Float32
    getter? looping : Bool
    getter seed : UInt64
    getter emitters : Array(EmitterSpec)

    def initialize(@name : String = "Effect", *, duration : Number = 2.0_f32,
                   @looping : Bool = true, @seed : UInt64 = 1_u64,
                   @emitters : Array(EmitterSpec) = [EmitterSpec.new])
      @duration = duration.to_f32
      validate!
    end

    def validate! : Nil
      raise ArgumentError.new("Effect duration must be positive") unless @duration.finite? && @duration > 0
      names = Set(String).new
      @emitters.each do |emitter|
        emitter.validate!
        raise ArgumentError.new("Duplicate emitter name #{emitter.name.inspect}") if names.includes?(emitter.name)
        names << emitter.name
      end
      @emitters.each do |emitter|
        emitter.sub_emitters.each do |sub|
          raise ArgumentError.new("Sub-emitter target #{sub.target.inspect} not found") unless names.includes?(sub.target)
        end
      end
    end

    def instantiate(seed : UInt64 = @seed) : Instance
      Instance.new(self, seed)
    end

    def self.load(source : Garnet::Content::Source) : self
      from_json(source.open(&.gets_to_end))
    end

    def to_json : String
      JSON.build(indent: 2) do |json|
        json.object do
          json.field "schema", SCHEMA
          json.field "version", 1
          json.field "name", @name
          json.field "duration", @duration
          json.field "looping", @looping
          json.field "seed", @seed
          json.field "emitters" do
            json.array do
              @emitters.each { |emitter| write_emitter_json(json, emitter) }
            end
          end
        end
      end
    end

    def self.from_json(text : String) : self
      data = JSON.parse(text).as_h? || raise ArgumentError.new("VFX document must be a JSON object")
      if schema = data["schema"]?.try(&.as_s?)
        raise ArgumentError.new("Unsupported VFX schema #{schema.inspect}") unless schema == SCHEMA
      end
      name = data["name"]?.try(&.as_s?) || "Effect"
      duration = read_f32(data, "duration", 2.0_f32)
      looping = read_bool(data, "looping", true)
      seed = (data["seed"]?.try(&.as_i64?) || 1_i64).to_u64
      emitters = (data["emitters"]?.try(&.as_a?) || [] of JSON::Any).map { |raw| parse_emitter(raw) }
      new(name, duration: duration, looping: looping, seed: seed, emitters: emitters)
    end

    private def write_emitter_json(json : JSON::Builder, emitter : EmitterSpec) : Nil
      json.object do
        json.field "name", emitter.name
        json.field "enabled", emitter.enabled?
        json.field "rate", emitter.rate
        json.field "max_particles", emitter.max_particles
        json.field "shape", emitter.shape.to_wire
        json.field "shape_radius", emitter.shape_radius
        json.field "shape_extents", [emitter.shape_extents.x, emitter.shape_extents.y, emitter.shape_extents.z]
        json.field "cone_angle", emitter.cone_angle
        json.field "shell_only", emitter.shell_only?
        json.field "lifetime", emitter.lifetime.to_json_array
        json.field "speed", emitter.speed.to_json_array
        json.field "direction", [emitter.direction.x, emitter.direction.y, emitter.direction.z]
        json.field "spread", emitter.spread
        json.field "gravity", [emitter.gravity.x, emitter.gravity.y, emitter.gravity.z]
        json.field "drag", emitter.drag
        json.field "vortex_strength", emitter.vortex_strength
        json.field "turbulence_strength", emitter.turbulence_strength
        json.field "turbulence_frequency", emitter.turbulence_frequency
        json.field "initial_rotation", emitter.initial_rotation.to_json_array
        json.field "rotation_speed", emitter.rotation_speed.to_json_array
        json.field "tiles_x", emitter.tiles_x
        json.field "tiles_y", emitter.tiles_y
        json.field "flipbook_fps", emitter.flipbook_fps
        json.field "render_mode", emitter.render_mode.to_wire
        json.field "blend", emitter.blend.to_wire
        json.field "soft_depth", emitter.soft_depth
        json.field "emissive_scale", emitter.emissive_scale
        json.field "texture", emitter.texture if emitter.texture
        json.field "material", emitter.material if emitter.material
        json.field "sprite_material", emitter.sprite_material if emitter.sprite_material
        write_bursts_json(json, emitter.bursts)
        write_curves_json(json, emitter.size_curve, emitter.color_curve)
        write_sub_emitters_json(json, emitter.sub_emitters)
      end
    end

    private def write_bursts_json(json : JSON::Builder, bursts : Array(Burst)) : Nil
      json.field "bursts" do
        json.array do
          bursts.each do |burst|
            json.object do
              json.field "time", burst.time
              json.field "count", burst.count
              json.field "cycles", burst.cycles
              json.field "interval", burst.interval
            end
          end
        end
      end
    end

    private def write_curves_json(json : JSON::Builder, sizes : Array(FloatKeyframe), colors : Array(ColorKeyframe)) : Nil
      json.field "size_curve" do
        json.array do
          sizes.each do |key|
            json.object do
              json.field "time", key.time
              json.field "value", key.value
            end
          end
        end
      end
      json.field "color_curve" do
        json.array do
          colors.each do |key|
            json.object do
              json.field "time", key.time
              json.field "color", [key.color.red, key.color.green, key.color.blue, key.color.alpha]
            end
          end
        end
      end
    end

    private def write_sub_emitters_json(json : JSON::Builder, subs : Array(SubEmitterSpec)) : Nil
      json.field "sub_emitters" do
        json.array do
          subs.each do |sub|
            json.object do
              json.field "trigger", sub.trigger.to_wire
              json.field "target", sub.target
              json.field "count", sub.count
              json.field "inherit_velocity", sub.inherit_velocity
            end
          end
        end
      end
    end

    private def self.read_material(data, key) : String?
      return unless value = data[key]?
      value.as_s? || raise ArgumentError.new("#{key} must be a material ID")
    end

    private def self.parse_emitter(raw : JSON::Any) : EmitterSpec
      data = raw.as_h? || raise ArgumentError.new("Emitter entry must be a JSON object")
      EmitterSpec.new(
        data["name"]?.try(&.as_s?) || "default",
        rate: read_f32(data, "rate", 20_f32),
        bursts: parse_bursts(data["bursts"]?),
        max_particles: data["max_particles"]?.try(&.as_i?) || 512,
        shape: ShapeKind.from_wire(data["shape"]?.try(&.as_s?) || "point"),
        shape_radius: read_f32(data, "shape_radius", 0.5_f32),
        shape_extents: read_vec3(data["shape_extents"]?, Garnet::Math::Vec3.new(1_f32, 1_f32, 1_f32)),
        cone_angle: read_f32(data, "cone_angle", 25_f32),
        shell_only: read_bool(data, "shell_only", false),
        lifetime: read_range(data["lifetime"]?, FloatRange.new(0.8_f32, 1.2_f32)),
        speed: read_range(data["speed"]?, FloatRange.new(2_f32, 4_f32)),
        direction: read_vec3(data["direction"]?, Garnet::Math::Vec3.new(0_f32, 1_f32, 0_f32)),
        spread: read_f32(data, "spread", 15_f32),
        gravity: read_vec3(data["gravity"]?, Garnet::Math::Vec3.new(0_f32, -2_f32, 0_f32)),
        drag: read_f32(data, "drag", 0_f32),
        vortex_strength: read_f32(data, "vortex_strength", 0_f32),
        turbulence_strength: read_f32(data, "turbulence_strength", 0_f32),
        turbulence_frequency: read_f32(data, "turbulence_frequency", 1_f32),
        initial_rotation: read_range(data["initial_rotation"]?, FloatRange.new(0_f32, 0_f32)),
        rotation_speed: read_range(data["rotation_speed"]?, FloatRange.new(0_f32, 0_f32)),
        size_curve: parse_size_curve(data["size_curve"]?),
        color_curve: parse_color_curve(data["color_curve"]?),
        tiles_x: data["tiles_x"]?.try(&.as_i?) || 1,
        tiles_y: data["tiles_y"]?.try(&.as_i?) || 1,
        flipbook_fps: read_f32(data, "flipbook_fps", 0_f32),
        render_mode: RenderMode.from_wire(data["render_mode"]?.try(&.as_s?) || "billboard"),
        blend: BlendMode.from_wire(data["blend"]?.try(&.as_s?) || "alpha"),
        soft_depth: read_f32(data, "soft_depth", 0_f32),
        emissive_scale: read_f32(data, "emissive_scale", 1_f32),
        texture: data["texture"]?.try(&.as_s?),
        material: read_material(data, "material"),
        sprite_material: read_material(data, "sprite_material"),
        sub_emitters: parse_sub_emitters(data["sub_emitters"]?),
        enabled: read_bool(data, "enabled", true)
      )
    end

    private def self.parse_bursts(raw : JSON::Any?) : Array(Burst)
      return [] of Burst unless raw
      arr = raw.as_a? || raise ArgumentError.new("bursts must be an array")
      arr.map do |item|
        obj = item.as_h? || raise ArgumentError.new("burst must be an object")
        Burst.new(read_f32(obj, "time", 0_f32), obj["count"]?.try(&.as_i?) || 1,
          obj["cycles"]?.try(&.as_i?) || 1, read_f32(obj, "interval", 0_f32))
      end
    end

    private def self.parse_size_curve(raw : JSON::Any?) : Array(FloatKeyframe)
      return [FloatKeyframe.new(0_f32, 0.25_f32), FloatKeyframe.new(1_f32, 0.05_f32)] unless raw
      arr = raw.as_a? || raise ArgumentError.new("size_curve must be an array")
      arr.map do |item|
        obj = item.as_h? || raise ArgumentError.new("size_curve keyframe must be an object")
        FloatKeyframe.new(read_f32(obj, "time", 0_f32), read_f32(obj, "value", 0.25_f32))
      end.sort_by!(&.time)
    end

    private def self.parse_color_curve(raw : JSON::Any?) : Array(ColorKeyframe)
      unless raw
        return [
          ColorKeyframe.new(0_f32, Garnet::Color::WHITE),
          ColorKeyframe.new(1_f32, Garnet::Color.new(1_f32, 1_f32, 1_f32, 0_f32)),
        ]
      end
      arr = raw.as_a? || raise ArgumentError.new("color_curve must be an array")
      arr.map do |item|
        obj = item.as_h? || raise ArgumentError.new("color_curve keyframe must be an object")
        ColorKeyframe.new(read_f32(obj, "time", 0_f32), read_color(obj["color"]?))
      end.sort_by!(&.time)
    end

    private def self.parse_sub_emitters(raw : JSON::Any?) : Array(SubEmitterSpec)
      return [] of SubEmitterSpec unless raw
      arr = raw.as_a? || raise ArgumentError.new("sub_emitters must be an array")
      arr.map do |item|
        obj = item.as_h? || raise ArgumentError.new("sub_emitter must be an object")
        SubEmitterSpec.new(
          SubEmitterTrigger.from_wire(obj["trigger"]?.try(&.as_s?) || "death"),
          obj["target"]?.try(&.as_s?) || "",
          obj["count"]?.try(&.as_i?) || 1,
          read_f32(obj, "inherit_velocity", 0_f32)
        )
      end
    end

    private def self.read_f32(data : Hash(String, JSON::Any), key : String, default : Float32) : Float32
      raw = data[key]?
      return default unless raw
      to_f32(raw)
    end

    private def self.to_f32(raw : JSON::Any) : Float32
      if num = raw.as_f?
        num.to_f32
      elsif num = raw.as_i?
        num.to_f32
      else
        raise ArgumentError.new("Expected numeric value")
      end
    end

    private def self.read_bool(data : Hash(String, JSON::Any), key : String, default : Bool) : Bool
      raw = data[key]?
      return default unless raw
      bval = raw.as_bool?
      if !bval.nil?
        bval
      else
        raise ArgumentError.new("Expected boolean for #{key}")
      end
    end

    private def self.read_vec3(raw : JSON::Any?, default : Garnet::Math::Vec3) : Garnet::Math::Vec3
      return default unless raw
      arr = raw.as_a? || raise ArgumentError.new("Expected 3-element vector")
      raise ArgumentError.new("Expected 3-element vector") unless arr.size == 3
      Garnet::Math::Vec3.new(to_f32(arr[0]), to_f32(arr[1]), to_f32(arr[2]))
    end

    private def self.read_range(raw : JSON::Any?, default : FloatRange) : FloatRange
      return default unless raw
      if arr = raw.as_a?
        raise ArgumentError.new("Expected 2-element range") unless arr.size == 2
        FloatRange.new(to_f32(arr[0]), to_f32(arr[1]))
      else
        val = to_f32(raw)
        FloatRange.new(val, val)
      end
    end

    private def self.read_color(raw : JSON::Any?) : Garnet::Color
      return Garnet::Color::WHITE unless raw
      arr = raw.as_a? || raise ArgumentError.new("Expected RGBA array")
      raise ArgumentError.new("Expected 3 or 4 color components") unless arr.size == 3 || arr.size == 4
      alpha = arr.size == 4 ? to_f32(arr[3]) : 1_f32
      Garnet::Color.new(to_f32(arr[0]), to_f32(arr[1]), to_f32(arr[2]), alpha)
    end
  end
end
