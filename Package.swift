// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Expansion",
    platforms: [
        .iOS(.v26)
    ],
    products: [
        .library(
            name: "Expansion",
            targets: ["Expansion"]
        ),
        .library(
            name: "ExpansionWidget",
            targets: ["ExpansionWidget"]
        ),
    ],
    targets: [
        .target(name: "Expansion"),
        .target(name: "ExpansionWidget"),
    ]
)
