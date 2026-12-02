// swift-tools-version:5.10
import Foundation
import PackageDescription

// Info.plist is embedded into the executable as well, so `swift run` and
// running from Xcode get the camera usage description (macOS requires it
// before it will show the camera permission prompt).
let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let embedInfoPlist: [LinkerSetting] = [
    .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist",
                  "-Xlinker", "\(packageDir)/Resources/Info.plist"], .when(platforms: [.macOS])),
]

let package = Package(
    name: "PlateScout",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PlateScout", targets: ["PlateScout"]),
        .library(name: "PlateScoutCore", targets: ["PlateScoutCore"]),
    ],
    targets: [
        // Platform-neutral logic: plate parsing, OpenALPR JSON, MCP client, lookup service.
        // Builds on Linux too, so the unit tests run anywhere.
        .target(name: "PlateScoutCore", dependencies: ["COpenALPR"]),

        // Runtime (dlopen) loader for OpenALPR's C API. No link-time dependency.
        .target(name: "COpenALPR", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),

        // The macOS SwiftUI app (camera, OpenALPR bridge, UI).
        .executableTarget(
            name: "PlateScout",
            dependencies: ["PlateScoutCore"],
            path: "Sources/PlateScout",
            linkerSettings: embedInfoPlist
        ),

        .testTarget(
            name: "PlateScoutCoreTests",
            dependencies: ["PlateScoutCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
