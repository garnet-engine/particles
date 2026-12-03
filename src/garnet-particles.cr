require "json"
require "garnet-math"
require "garnet-color"
require "garnet-content"
require "garnet-jobs"
require "garnet-graphics"
require "./garnet-particles/*"

Garnet::Content::Importer.register(
  Garnet::Content::Importer.loader("vfx", [".vfx.json"], Garnet::Particles::EffectSpec))
