// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "SpeechBench",
  platforms: [.macOS(.v15)],
  dependencies: [
    // No traits: speech recognition only, without text-to-speech, diarization and the NeMo binary.
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.7", traits: [])
  ],
  targets: [
    .executableTarget(
      name: "SpeechBench",
      dependencies: [.product(name: "FluidAudio", package: "FluidAudio")])
  ]
)
