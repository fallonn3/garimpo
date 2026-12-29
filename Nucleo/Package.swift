// swift-tools-version: 5.9
// Regras puras do Garimpo: nada de tela aqui, para poder testar em Linux (bem mais barato que Mac).
import PackageDescription

let package = Package(
    name: "Nucleo",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "Nucleo", targets: ["Nucleo"])],
    targets: [
        .target(name: "Nucleo"),
        .testTarget(name: "NucleoTests", dependencies: ["Nucleo"]),
    ]
)
