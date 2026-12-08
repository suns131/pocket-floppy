// swift-tools-version: 6.0
// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at
// https://mozilla.org/MPL/2.0/.
//
// Pocket Floppy: ArtemisKit as it came (github.com/OWCramer/ArtemisKit at 2c626b3), without its
// developer tool and tests. Changed files are listed in POCKET.md.

import PackageDescription

let package = Package(
    name: "ArtemisKit",
    platforms: [.iOS(.v18), .macOS(.v15), .tvOS(.v18)],
    products: [
        .library(name: "ArtemisKit", targets: ["ArtemisKit"]),
    ],
    targets: [
        .target(name: "ArtemisKit", dependencies: ["CLua", "CVorbis", "CVideo"]),
        .target(
            name: "CVideo",
            exclude: ["README.md", "ogg/COPYING", "theora/COPYING"],
            cSettings: [.headerSearchPath("theora")]
        ),
        .target(name: "CVorbis", exclude: ["README.md"], cSettings: []),
        .target(name: "CLua", exclude: ["README.md", "COPYRIGHT"], cSettings: []),
    ]
)
